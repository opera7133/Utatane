import Foundation

/// A small cooperative subset for guest code using _beginthreadex.
/// Workers share the caller's deadline and run once per host call at most.
final class GuestWorkers {
    private final class Worker {
        let entry: Word
        let arg: Word
        var finished = false
        var condition: Word?
        var wakeAt: Word = 0
        var tls: [Word: Word]
        var error: Word = 0

        init(_ entry: Word, _ arg: Word, tls: [Word: Word]) {
            self.entry = entry
            self.arg = arg
            self.tls = tls.mapValues { _ in 0 }
        }
    }

    private var workers: [Worker] = []
    private var active: Worker?
    private(set) var threadID: Word = 1

    func create(_ a: [Word], in vm: VM) throws -> Word {
        guard vm.dependency != nil, a[0] == 0, a[1] <= maxFrame, a[4] == 0, workers.count < 4,
              vm.extensions.images.contains(where: { image in
                  a[2] >= image.base && image.sections.contains { $0.1 == 5 && $0.0.contains(a[2] - image.base) }
              }) else { return 0 }
        let handle = Word(0x28000 + workers.count)
        if a[5] != 0 {
            try vm.put32(a[5], Word(workers.count + 2))
        }
        workers.append(Worker(a[2], a[3], tls: vm.tls))
        vm.threadHandles.insert(handle)
        return handle
    }

    func pause(_ condition: Word?, timeout: Word, in vm: VM) -> Word {
        guard let active, timeout > 0 else { return vm.fail(1460) }
        active.condition = condition
        active.wakeAt = timeout == 0xFFFF_FFFF ? .max : DispatchTime.now().uptimeNanoseconds + timeout * 1_000_000
        cpu_worker_pause(vm.cpu)
        return 1
    }

    func wake(_ condition: Word, all: Bool) {
        for worker in workers where worker.condition == condition {
            worker.wakeAt = 0
            worker.condition = nil
            if !all {
                break
            }
        }
    }

    func wait(_ handle: Word) -> Word? {
        guard handle >= 0x28000, handle < 0x28000 + Word(workers.count) else { return nil }
        return workers[Int(handle - 0x28000)].finished ? 0 : 258
    }

    func stop() {
        for worker in workers {
            worker.finished = true
        }
    }

    func step(in vm: VM, deadline: Word) throws {
        for (index, worker) in workers.enumerated() where !worker.finished {
            let now = DispatchTime.now().uptimeNanoseconds
            guard worker.wakeAt <= now else { continue }
            guard now < deadline else { throw HostError("guest worker timed out") }
            let expired = worker.condition != nil
            if expired {
                worker.error = 1460
                worker.condition = nil
            }
            active = worker
            threadID = Word(index + 2)
            swap(&vm.tls, &worker.tls)
            swap(&vm.lastError, &worker.error)
            defer {
                swap(&vm.tls, &worker.tls)
                swap(&vm.lastError, &worker.error)
                threadID = 1
                active = nil
            }
            var finished = false
            try check(cpu_worker_step(vm.cpu, UInt32(index), UInt32(worker.entry), UInt32(worker.arg), expired, max(1, (deadline - now) / 1000), &finished))
            worker.finished = finished
        }
    }
}
