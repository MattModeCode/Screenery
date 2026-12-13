# Performance on an M5 Pro

The isolated desktop renderer used **0.013–0.024% of one CPU core** and **about 65 MiB of resident memory** across the four presets. These measurements cover a short run in reduced power mode. They exclude the gallery and the macOS compositor.

| Landscape | CPU, one core | Resident memory | Physical footprint | Process CPU energy | Full redraws in reference run |
|---|---:|---:|---:|---:|---:|
| Sakura | 0.0236% | 65.03 MiB | 24.28 MiB | 0.43 mJ | 6 |
| The Silent Temple | 0.0229% | 65.02 MiB | 24.25 MiB | 0.32 mJ | 3 |
| Kingdom of Mist | 0.0225% | 64.88 MiB | 24.03 MiB | 0.34 mJ | 10 |
| The Last Summit | 0.0134% | 65.09 MiB | 24.31 MiB | 1.83 mJ | 8 |

[Raw playback, pause and reference samples](Tests/results.txt) · [Benchmark source](Tests/Benchmark.swift)

## Conditions

Apple M5 Pro, 48 GB, macOS 27.2.1, one display at 3456 × 2234, AC power, Low Power Mode off, Reduce Motion off. The OS reported fair thermal pressure, so the renderer requested 15 fps and reduced particle density. Each sample used a fresh process, a one-second warm-up and about five seconds of measurement. CPU time came from getrusage. Process CPU energy and memory came from proc_pid_rusage. Short energy samples are noisy.

In version 1.0, after using the gallery, generating a local edit and cycling the matching still, the installed app with the gallery closed showed about 90 MB of memory in top and 246 MiB of RSS in ps. These counters account for shared and cached pages differently. The full app exceeded the 100 MB RSS target in that test.

## Background playback in version 1.1

With the editor closed, the installed Screenery Player used about 75–87 MiB RSS in spot checks on the same Mac. The scene was The Silent Temple with snow. The player kept its process ID and continued rendering different frames after both ⌘Q and closing the window. Reopening the editor did not start a second player. These observations cover one display and exclude WindowServer. The benchmark table above measures the standalone renderer.

## What the comparison shows

The stress test displays the same animation and also asks the CPU to rasterize its presentation layer at full display resolution 30 times per second. It used 96.5–99.4% of one core and completed only 0.56–2.0 redraws per second. Moving playback to the compositor avoids that application work.

The GPU counter returned no usable samples. WindowServer, display power and foreground responsiveness were outside the measurement. These results cannot establish a tenfold reduction in total energy at equal frame rates or zero system impact.

## Reproduce

Use a logged-in Mac desktop with part of the wallpaper visible. Run the following from the checkout. The final argument is seconds per sample.

```sh
bash package.sh
bash Tests/test.sh
bash Tests/benchmark.sh 5
```

The benchmark opens temporary desktop windows and writes `build/benchmark.txt`. Check the visibility, thermal, battery and motion columns before comparing runs. The playback tests check animation removal during pause and simulated sleep, restoration on wake, saver loading and options, matching still export and recovery from a failed display restore.
