#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

typedef struct guest_cpu guest_cpu;
typedef void (*import_handler)(void *, uint64_t);
// Stay below the parent's five-second request deadline. An x86_64 helper
// running under Rosetta may also translate the emulator's generated code.
#if defined(__x86_64__)
#define CPU_TIMEOUT_US 4700000
#else
#define CPU_TIMEOUT_US 3800000
#endif
enum {
    CPU_THUNKS = 0x100000, CPU_RETURN = 0x110000, CPU_STACK_END = 0x8000000,
    CPU_GDT = 0x9000000, CPU_TEB = 0x9001000
};
int cpu_open(guest_cpu **cpu, bool wide, void *context, import_handler handler);
void cpu_close(guest_cpu *cpu);
void guest_stop(guest_cpu *cpu);
const char *cpu_error(int status);
int cpu_map(guest_cpu *cpu, uint64_t address, size_t size, unsigned access);
int cpu_protect(guest_cpu *cpu, uint64_t address, size_t size, unsigned access);
int cpu_read(guest_cpu *cpu, uint64_t address, void *bytes, size_t size);
int cpu_write(guest_cpu *cpu, uint64_t address, const void *bytes, size_t size);
int cpu_call(guest_cpu *cpu, uint64_t address, const uint64_t *args, size_t count, uint64_t timeout_us, uint64_t *result);
int cpu_args(guest_cpu *cpu, uint64_t *args, size_t count);
int cpu_result(guest_cpu *cpu, uint64_t value);
int cpu_save_jump(guest_cpu *cpu, uint32_t *state);
int cpu_restore_jump(guest_cpu *cpu, const uint32_t *state);
int cpu_high_result(guest_cpu *cpu, uint32_t high);
int cpu_eax(guest_cpu *cpu, uint32_t *value);
int cpu_prepend_calls(guest_cpu *cpu, const uint32_t *frame, size_t count, size_t arguments);

// Cooperative PE32 guest workers, scheduled only between host calls.
int cpu_worker_step(guest_cpu *cpu, unsigned slot, uint32_t entry, uint32_t arg, bool expired, uint64_t timeout, bool *finished);
void cpu_worker_pause(guest_cpu *cpu);
