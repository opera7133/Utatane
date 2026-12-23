#include "CPU.h"
#include <stdlib.h>
#include <unicorn/unicorn.h>

// Guest addresses never become host pointers. Only the Unicorn API accesses them.
struct guest_cpu {
    uc_engine *engine;
    bool wide;
    void *context;
    import_handler handler;
    uc_context *workers[4], *primary;
    uint8_t worker_teb[4][4096];
    bool pausing, resuming;
    unsigned active;
};

#define CHECK(call) do { uc_err err = (call); if (err != UC_ERR_OK) return err; } while (0)
static const int arg_regs[] = {UC_X86_REG_RCX, UC_X86_REG_RDX, UC_X86_REG_R8, UC_X86_REG_R9};

static void dispatch(uc_engine *engine, uint64_t address, uint32_t size, void *data) {
    guest_cpu *cpu = data;
    if (cpu->resuming) { cpu->resuming = false; return; }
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
    if (cpu && cpu->engine) {
        for (int i = 0; i < 4; ++i) if (cpu->workers[i]) uc_context_free(cpu->workers[i]);
        if (cpu->primary) uc_context_free(cpu->primary);
        uc_close(cpu->engine);
    }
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

// PE32 C setjmp/longjmp. Keep the jump buffer in guest memory. The thunk's
// ret resumes the saved caller, without exposing a host jmp_buf to the guest.
static const int jump_regs[] = {UC_X86_REG_EBP, UC_X86_REG_EBX, UC_X86_REG_EDI, UC_X86_REG_ESI, UC_X86_REG_ESP};
int cpu_save_jump(guest_cpu *cpu, uint32_t *state) {
    if (cpu->wide) return UC_ERR_ARG;
    for (int i = 0; i < 5; ++i) CHECK(uc_reg_read(cpu->engine, jump_regs[i], &state[i]));
    return uc_mem_read(cpu->engine, state[4], &state[5], 4);
}
static uint32_t stack_top(guest_cpu *cpu) {
    return cpu->active ? 0x07000000 + (cpu->active << 20) : CPU_STACK_END;
}
int cpu_restore_jump(guest_cpu *cpu, const uint32_t *state) {
    if (cpu->wide || state[4] < stack_top(cpu) - (1 << 20) || state[4] > stack_top(cpu) - 4) return UC_ERR_ARG;
    for (int i = 0; i < 5; ++i) CHECK(uc_reg_write(cpu->engine, jump_regs[i], &state[i]));
    return uc_mem_write(cpu->engine, state[4], &state[5], 4);
}
int cpu_high_result(guest_cpu *cpu, uint32_t high) {
    return uc_reg_write(cpu->engine, UC_X86_REG_EDX, &high);
}
int cpu_eax(guest_cpu *cpu, uint32_t *value) {
    return uc_reg_read(cpu->engine, UC_X86_REG_EAX, value);
}
// Replace a PE32 stdcall return with calls to other stdcall functions. The
// last return restores the original continuation and the post-call ESP.
int cpu_prepend_calls(guest_cpu *cpu, const uint32_t *frame, size_t count, size_t arguments) {
    if (cpu->wide || count > 264 || (arguments != 1 && arguments != 3) || count <= arguments) return UC_ERR_ARG;
    uint32_t sp, resume;
    CHECK(uc_reg_read(cpu->engine, UC_X86_REG_ESP, &sp));
    if (sp < stack_top(cpu) - (1 << 20) + count * 4 || sp > stack_top(cpu) - (arguments + 1) * 4) return UC_ERR_ARG;
    CHECK(uc_mem_read(cpu->engine, sp, &resume, 4));
    sp += arguments * 4;
    CHECK(uc_mem_write(cpu->engine, sp, &resume, 4));
    sp -= count * 4;
    CHECK(uc_mem_write(cpu->engine, sp, frame, count * 4));
    return uc_reg_write(cpu->engine, UC_X86_REG_ESP, &sp);
}

void cpu_worker_pause(guest_cpu *cpu) {
    if (!cpu->active) return;
    cpu->pausing = true;
    uc_emu_stop(cpu->engine);
}

// The caller terminates the VM on any Unicorn error. Suspended workers
// retain registers, stack and TEB, but share the mapped DLLs and heap.
int cpu_worker_step(guest_cpu *cpu, unsigned slot, uint32_t entry, uint32_t arg, bool expired, uint64_t timeout, bool *finished) {
    if (cpu->wide || slot >= 4 || cpu->active || !timeout) return UC_ERR_ARG;
    uc_engine *uc = cpu->engine;
    uint8_t main_teb[4096];
    uint32_t ip = entry;
    if (!cpu->primary) CHECK(uc_context_alloc(uc, &cpu->primary));
    CHECK(uc_context_save(uc, cpu->primary));
    CHECK(uc_mem_read(uc, CPU_TEB, main_teb, sizeof main_teb));
    cpu->active = slot + 1;
    if (cpu->workers[slot]) {
        CHECK(uc_context_restore(uc, cpu->workers[slot]));
        CHECK(uc_mem_write(uc, CPU_TEB, cpu->worker_teb[slot], sizeof main_teb));
        CHECK(uc_reg_read(uc, UC_X86_REG_EIP, &ip));
        // The pause happened before the wait thunk's ret instruction.
        if (expired) CHECK(cpu_result(cpu, 0));
        cpu->resuming = true;
    } else {
        CHECK(uc_context_alloc(uc, &cpu->workers[slot]));
        uint32_t top = stack_top(cpu), bottom = top - (1 << 20), sp = top - 8;
        uint32_t frame[] = {CPU_RETURN, arg}, thread[] = {UINT32_MAX, top, bottom};
        CHECK(uc_mem_map(uc, bottom, 1 << 20, UC_PROT_READ | UC_PROT_WRITE));
        CHECK(uc_mem_write(uc, sp, frame, sizeof frame));
        CHECK(uc_mem_write(uc, CPU_TEB, thread, sizeof thread));
        CHECK(uc_reg_write(uc, UC_X86_REG_ESP, &sp));
    }
    cpu->pausing = false;
    CHECK(uc_emu_start(uc, ip, CPU_RETURN, timeout, 0));
    CHECK(uc_reg_read(uc, UC_X86_REG_EIP, &ip));
    *finished = ip == CPU_RETURN;
    if (!*finished && (!cpu->pausing || ip < CPU_THUNKS || ip >= CPU_RETURN)) return -1;
    CHECK(uc_context_save(uc, cpu->workers[slot]));
    CHECK(uc_mem_read(uc, CPU_TEB, cpu->worker_teb[slot], sizeof main_teb));
    CHECK(uc_mem_write(uc, CPU_TEB, main_teb, sizeof main_teb));
    CHECK(uc_context_restore(uc, cpu->primary));
    cpu->active = 0;
    return UC_ERR_OK;
}
