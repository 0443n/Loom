import Darwin
import LoomBenchDarwin

public enum LoomBenchCounters {
    private struct TaskInfo {
        let words: ArraySlice<integer_t>

        init(_ flavor: Int32, size: Int) {
            var count = mach_msg_type_number_t(size / MemoryLayout<integer_t>.stride)
            var buffer = [integer_t](repeating: 0, count: Int(count))
            let result = task_info(mach_task_self_, task_flavor_t(flavor), &buffer, &count)
            words = result == KERN_SUCCESS ? buffer.prefix(Int(count)) : []
        }

        func value(at offset: Int?) -> UInt64 {
            guard let offset, offset % 4 == 0 else { return 0 }
            let index = offset / 4
            guard index >= 0, index + 1 < words.count else { return 0 }
            return UInt64(UInt32(bitPattern: words[index])) | (UInt64(UInt32(bitPattern: words[index + 1])) << 32)
        }
    }

    package static func footprint() -> UInt64 {
        let info = TaskInfo(TASK_VM_INFO, size: MemoryLayout<task_vm_info_data_t>.size)
        return info.value(at: MemoryLayout<task_vm_info_data_t>.offset(of: \.phys_footprint))
    }

    public static func footprintKB() -> Double {
        Double(footprint()) / 1024
    }

    package static func power() -> (gpu: UInt64, interrupts: UInt64, idleWakeups: UInt64) {
        let info = TaskInfo(TASK_POWER_INFO_V2, size: MemoryLayout<task_power_info_v2>.size)
        return (info.value(at: MemoryLayout<task_power_info_v2>.offset(of: \.gpu_energy.task_gpu_utilisation)),
                info.value(at: MemoryLayout<task_power_info_v2>.offset(of: \.cpu_energy.task_interrupt_wakeups)),
                info.value(at: MemoryLayout<task_power_info_v2>.offset(of: \.cpu_energy.task_platform_idle_wakeups)))
    }

    package static func processInstructions() -> UInt64 {
        loom_process_instructions()
    }

    public static func counters() -> (instructions: UInt64, cycles: UInt64)? {
        let sample = loom_thread_sample()
        return sample.available ? (sample.instructions, sample.cycles) : nil
    }
}
