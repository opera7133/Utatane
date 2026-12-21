#include "CPU.h"
#include <stdlib.h>
#include <unicorn/unicorn.h>

// Guest addresses never become host pointers. Only the Unicorn API accesses them.
struct guest_cpu {
    uc_engine *engine;
    bool wide;
    void *context;
    import_handler handler;
};

#define CHECK(call) do { uc_err err = (call); if (err != UC_ERR_OK) return err; } while (0)
static const int arg_regs[] = {UC_X86_REG_RCX, UC_X86_REG_RDX, UC_X86_REG_R8, UC_X86_REG_R9};

static void dispatch(uc_engine *engine, uint64_t address, uint32_t size, void *data) {
    guest_cpu *cpu = data;
    cpu->handler(cpu->context, address);
}

int cpu_open(guest_cpu **out, bool wide, void *context, import_handler handler) {
    guest_cpu *cpu = calloc(1, sizeof(*cpu));
    if (!cpu) return UC_ERR_NOMEM;
    *out = cpu; // Caller closes even after a partial initialization.
    cpu->wide = wide;
    cpu->context = context;
    cpu->handler = handler;
    CHECK(uc_open(UC_ARCH_X86, wide ? UC_MODE_64 : UC_MODE_32, &cpu->engine));
    uc_engine *uc = cpu->engine;
    // Windows starts a thread with FP exceptions masked, double precision
    // and round-to-nearest. Initialize once so the CRT can change it later.
    uint32_t mxcsr = 0x1f80, control = 0x027f, tags = 0xffff;
    CHECK(uc_reg_write(uc, UC_X86_REG_MXCSR, &mxcsr));
    CHECK(uc_reg_write(uc, UC_X86_REG_FPCW, &control));
    CHECK(uc_reg_write(uc, UC_X86_REG_FPTAG, &tags));
    uc_hook hook;
    CHECK(uc_mem_map(uc, CPU_THUNKS, CPU_RETURN - CPU_THUNKS + 4096, UC_PROT_READ | UC_PROT_EXEC));
    CHECK(uc_hook_add(uc, &hook, UC_HOOK_CODE, dispatch, cpu, CPU_THUNKS, CPU_RETURN - 1));
    const uint32_t stack_size = 1 << 20, bottom = CPU_STACK_END - stack_size;
    CHECK(uc_mem_map(uc, bottom, stack_size, UC_PROT_READ | UC_PROT_WRITE));
    CHECK(uc_mem_map(uc, CPU_TEB, 4096, UC_PROT_READ | UC_PROT_WRITE));
    if (wide) {
        uint64_t thread[] = {UINT64_MAX, CPU_STACK_END, bottom, 0, 0, 0, CPU_TEB};
        CHECK(uc_mem_write(uc, CPU_TEB, thread, sizeof thread));
        CHECK(uc_reg_write(uc, UC_X86_REG_GS_BASE, &thread[6]));
    } else {
        // Flat data segment and FS-relative Windows thread environment block.
        uint64_t flat = 0x00cf93000000ffffULL;
        uint64_t gdt[] = {0, flat, flat | ((uint64_t)(CPU_TEB & 0xffffff) << 16)
                                        | ((uint64_t)(CPU_TEB >> 24) << 56)};
        uc_x86_mmr gdtr = {.base = CPU_GDT, .limit = sizeof gdt - 1};
        uint32_t data = 8, fs = 16;
        CHECK(uc_mem_map(uc, CPU_GDT, 4096, UC_PROT_READ));
        CHECK(uc_mem_write(uc, CPU_GDT, gdt, sizeof gdt));
        CHECK(uc_reg_write(uc, UC_X86_REG_GDTR, &gdtr));
        CHECK(uc_reg_write(uc, UC_X86_REG_DS, &data));
        CHECK(uc_reg_write(uc, UC_X86_REG_ES, &data));
        CHECK(uc_reg_write(uc, UC_X86_REG_SS, &data));
        CHECK(uc_reg_write(uc, UC_X86_REG_FS, &fs));
        uint32_t thread[] = {UINT32_MAX, CPU_STACK_END, bottom, 0, 0, 0, CPU_TEB};
        CHECK(uc_mem_write(uc, CPU_TEB, thread, sizeof thread));
    }
    return UC_ERR_OK;
}

void cpu_close(guest_cpu *cpu) {
    if (cpu && cpu->engine) uc_close(cpu->engine);
    free(cpu);
}
void guest_stop(guest_cpu *cpu) { uc_emu_stop(cpu->engine); }
const char *cpu_error(int status) { return uc_strerror(status); }
int cpu_map(guest_cpu *cpu, uint64_t address, size_t size, unsigned access) {
    return uc_mem_map(cpu->engine, address, size, access);
}
int cpu_protect(guest_cpu *cpu, uint64_t address, size_t size, unsigned access) {
    return uc_mem_protect(cpu->engine, address, size, access);
}
int cpu_read(guest_cpu *cpu, uint64_t address, void *bytes, size_t size) {
    return uc_mem_read(cpu->engine, address, bytes, size);
}
int cpu_write(guest_cpu *cpu, uint64_t address, const void *bytes, size_t size) {
    return uc_mem_write(cpu->engine, address, bytes, size);
}

int cpu_call(guest_cpu *cpu, uint64_t address, const uint64_t *args, size_t count, uint64_t timeout_us, uint64_t *result) {
    if (count > 4) return UC_ERR_ARG;
    uc_engine *uc = cpu->engine;
    uint32_t flags = 0x202;
    CHECK(uc_reg_write(uc, UC_X86_REG_EFLAGS, &flags));
    if (cpu->wide) {
        uint64_t frame[5] = {CPU_RETURN}; // return address and 32 bytes of shadow space
        uint64_t sp = CPU_STACK_END - sizeof frame;
        CHECK(uc_reg_write(uc, UC_X86_REG_RSP, &sp));
        CHECK(uc_mem_write(uc, sp, frame, sizeof frame));
        for (size_t i = 0; i < count; ++i) CHECK(uc_reg_write(uc, arg_regs[i], &args[i]));
    } else {
        uint32_t frame[5] = {CPU_RETURN};
        uint32_t sp = CPU_STACK_END - 4 * (count + 1);
        for (size_t i = 0; i < count; ++i) frame[i + 1] = (uint32_t)args[i];
        CHECK(uc_reg_write(uc, UC_X86_REG_ESP, &sp));
        CHECK(uc_mem_write(uc, sp, frame, 4 * (count + 1)));
    }
    CHECK(uc_emu_start(uc, address, CPU_RETURN, timeout_us, 0));
    uint64_t ip = 0;
    CHECK(uc_reg_read(uc, cpu->wide ? UC_X86_REG_RIP : UC_X86_REG_EIP, &ip));
    if (ip != CPU_RETURN) return -1;
    *result = 0;
    return uc_reg_read(uc, cpu->wide ? UC_X86_REG_RAX : UC_X86_REG_EAX, result);
}

int cpu_args(guest_cpu *cpu, uint64_t *args, size_t count) {
    uc_engine *uc = cpu->engine;
    uint64_t sp = 0;
    CHECK(uc_reg_read(uc, cpu->wide ? UC_X86_REG_RSP : UC_X86_REG_ESP, &sp));
    if (sp > CPU_STACK_END) return UC_ERR_ARG;
    for (size_t i = 0; i < count; ++i) {
        args[i] = 0;
        if (cpu->wide && i < 4) {
            CHECK(uc_reg_read(uc, arg_regs[i], &args[i]));
        } else {
            size_t width = cpu->wide ? 8 : 4;
            CHECK(uc_mem_read(uc, sp + width * (1 + i), &args[i], width));
        }
    }
    return UC_ERR_OK;
}
int cpu_result(guest_cpu *cpu, uint64_t value) {
    return uc_reg_write(cpu->engine, cpu->wide ? UC_X86_REG_RAX : UC_X86_REG_EAX, &value);
}
