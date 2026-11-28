# make profile: CPU (wall and cpu clock) and allocation profiles of N cache-miss searches through
# Serp.search. Run with bin/rails runner (development environment). See docs/performance.md.
require "fileutils"
require "stackprof"
require "memory_profiler"

Rails.logger.level = :warn
Rails.application.eager_load!
dir = Rails.root.join("tmp/perf")
FileUtils.mkdir_p(dir)

searches = Integer(ENV.fetch("PROFILE_N", "500"))
memory_searches = Integer(ENV.fetch("MEMORY_N", "100"))
words = %w[coffee laptop hotel flights pizza running shoes insurance python rails recipes weather]

# no_cache: always generate and parse; unique q per search, alternating engines.
workload = lambda do |count|
  count.times do |index|
    q = "#{words[index % words.size]} #{words[(index * 7) % words.size]} #{index}"
    Serp.search(Serp::Query.new(engine: Serp::ENGINES[index % Serp::ENGINES.size], q:, no_cache: true))
  end
end
workload.call(20) # warm-up: load code, fill method caches

profiles = %i[wall cpu].to_h do |mode|
  profile = StackProf.run(mode:, interval: 1000, raw: true) { workload.call(searches) }
  File.binwrite(dir.join("stackprof_#{mode}.dump"), Marshal.dump(profile))
  [ mode, profile ]
end
report = ->(mode) { StackProf::Report.new(profiles.fetch(mode)) }

# stackprof.json (speedscope and `stackprof --d3-flamegraph` read the raw dumps) is the wall profile.
File.open(dir.join("stackprof.json"), "w") { |file| report.call(:wall).print_json(file) }
File.open(dir.join("profile.txt"), "w") do |file|
  file.puts "Top 20 frames, #{searches} searches through Serp.search (cache miss), sampled every 1 ms"
  profiles.each_key do |mode|
    file.puts "\n== #{mode} clock (samples: #{profiles.fetch(mode)[:samples]}, sorted by self time)"
    report.call(mode).print_text(false, 20, nil, nil, nil, nil, file)
  end
end

result = MemoryProfiler.report(top: 20) { workload.call(memory_searches) }
result.pretty_print(to_file: dir.join("memory.txt").to_s, scale_bytes: true, detailed_report: false, allocated_strings: 10, retained_strings: 10)

puts File.read(dir.join("profile.txt")).lines.first(30).join
puts "\nWrote #{dir}/stackprof.json, stackprof_wall.dump, stackprof_cpu.dump, profile.txt, memory.txt"
