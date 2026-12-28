// ACXi macOS port: F5 overlay host telemetry (CPU/GPU name, RAM, CPU use).
// SPDX-License-Identifier: MPL-2.0
// Same ABI as acxi_hardware.cpp. GPU utilisation is not sampled (N/A).
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>
#include <sys/sysctl.h>

typedef struct HardwareStats {
    char cpu_name[128], gpu_name[256];
    double cpu_percent, gpu_percent;
    bool cpu_valid, gpu_valid;
    uint64_t sampled_at, ram_total, ram_used, process_bytes;
    uint32_t api_version;
} HardwareStats;
_Static_assert(sizeof(HardwareStats) == 448, "Rust snapshot ABI changed");

static char g_cpu[128], g_gpu[256];
static uint64_t g_last_cpu_ns, g_last_wall_ns;
static int g_cores = 1;

static uint64_t now_ns(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }

static uint64_t process_cpu_ns(void) {
    struct task_thread_times_info tt; mach_msg_type_number_t n = TASK_THREAD_TIMES_INFO_COUNT;
    struct mach_task_basic_info bi; mach_msg_type_number_t bn = MACH_TASK_BASIC_INFO_COUNT;
    uint64_t total = 0;
    if (task_info(mach_task_self(), TASK_THREAD_TIMES_INFO, (task_info_t)&tt, &n) == KERN_SUCCESS)
        total += (uint64_t)(tt.user_time.seconds + tt.system_time.seconds) * 1000000000ull
               + (uint64_t)(tt.user_time.microseconds + tt.system_time.microseconds) * 1000ull;
    if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t)&bi, &bn) == KERN_SUCCESS)
        total += (uint64_t)(bi.user_time.seconds + bi.system_time.seconds) * 1000000000ull
               + (uint64_t)(bi.user_time.microseconds + bi.system_time.microseconds) * 1000ull;
    return total;
}

void acxi_hardware_init(void *physical, void *instance, void *get_proc) {
    (void)physical; (void)instance; (void)get_proc;
    size_t len = sizeof g_cpu;
    if (sysctlbyname("machdep.cpu.brand_string", g_cpu, &len, NULL, 0) != 0) strcpy(g_cpu, "Apple Silicon");
    len = sizeof g_cores;
    if (sysctlbyname("hw.logicalcpu", &g_cores, &len, NULL, 0) != 0 || g_cores < 1) g_cores = 1;
    @autoreleasepool {
        id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
        snprintf(g_gpu, sizeof g_gpu, "%s", dev ? dev.name.UTF8String : "Apple GPU");
    }
    g_last_cpu_ns = process_cpu_ns(); g_last_wall_ns = now_ns();
}

void acxi_hardware_visible(bool visible) { (void)visible; }

void acxi_hardware_read(HardwareStats *out) {
    memset(out, 0, sizeof *out);
    memcpy(out->cpu_name, g_cpu, sizeof g_cpu);
    memcpy(out->gpu_name, g_gpu, sizeof g_gpu);
    uint64_t cpu = process_cpu_ns(), wall = now_ns();
    if (wall > g_last_wall_ns) {
        out->cpu_percent = 100.0 * (double)(cpu - g_last_cpu_ns) / (double)(wall - g_last_wall_ns) / g_cores;
        out->cpu_valid = true;
    }
    g_last_cpu_ns = cpu; g_last_wall_ns = wall;
    out->sampled_at = wall;
    uint64_t mem = 0; size_t len = sizeof mem;
    sysctlbyname("hw.memsize", &mem, &len, NULL, 0);
    out->ram_total = mem;
    vm_statistics64_data_t vm; mach_msg_type_number_t n = HOST_VM_INFO64_COUNT;
    if (host_statistics64(mach_host_self(), HOST_VM_INFO64, (host_info64_t)&vm, &n) == KERN_SUCCESS) {
        uint64_t used = (uint64_t)(vm.active_count + vm.wire_count + vm.compressor_page_count) * vm_page_size;
        out->ram_used = used < mem ? used : mem;
    }
    task_vm_info_data_t vi; mach_msg_type_number_t vn = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&vi, &vn) == KERN_SUCCESS)
        out->process_bytes = vi.phys_footprint;
}

void acxi_hardware_shutdown(void) {}
