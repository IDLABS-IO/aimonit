import Darwin
import Foundation

guard CommandLine.arguments.count == 3, let pid = Int32(CommandLine.arguments[1]),
  let seconds = Double(CommandLine.arguments[2])
else {
  fatalError("Usage: benchmark PID seconds")
}
let cores = ProcessInfo.processInfo.activeProcessorCount
let start = mach_absolute_time()
var scale = mach_timebase_info_data_t()
mach_timebase_info(&scale)
var initial: UInt64?
var identity: UInt64?
print("wall,seconds,cpu_ticks,bytes,total_cpu_percent")
while true {
  var r = rusage_info_v2()
  let ok = withUnsafeMutablePointer(to: &r) {
    proc_pid_rusage(
      pid, RUSAGE_INFO_V2, UnsafeMutableRawPointer($0).assumingMemoryBound(to: rusage_info_t?.self))
  }
  guard ok == 0, identity == nil || identity == r.ri_proc_start_abstime else { break }
  identity = r.ri_proc_start_abstime
  let elapsed = mach_absolute_time() - start
  let duration = Double(elapsed) * Double(scale.numer) / Double(scale.denom) / 1e9
  let ticks = r.ri_user_time + r.ri_system_time
  if initial == nil { initial = ticks }
  print(
    "\(Date().ISO8601Format()),\(duration),\(ticks),\(r.ri_phys_footprint),\(Double(ticks-initial!)/Double(elapsed)/Double(cores)*100)"
  )
  fflush(nil)
  if duration >= seconds { break }
  Thread.sleep(forTimeInterval: 5)
}
