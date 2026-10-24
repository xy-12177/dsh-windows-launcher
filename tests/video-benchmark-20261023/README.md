# Historical benchmark, 2026-10-23

`summary.json` describes the original static launcher and isolated 15/30-second
video experiments. These are historical measurements, not performance numbers
for the current 20-second launcher.

The summary and measurement sources are retained. Raw CSV/JSON samples,
preflight screenshots and the machine-specific orchestration script were
removed during release cleanup. Filenames inside the summary refer to that
original experiment; the raw files are no longer distributed.

`Measure-VideoTrial.ps1 -VideoPath <file> -RunName <name> -OutputDirectory <dir>`
can repeat an isolated video measurement. `Measure-Baselines.ps1 -Mode Static`
must be used with the historical static launcher (commit `22c1613`) for a
comparable static baseline.

Use `../Measure-LauncherPresentation.ps1 -Case video` for the current launcher.
