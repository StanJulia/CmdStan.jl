# CmdStan.jl: high-level plan

**Goal.** One StanJulia package that drives every CmdStan method from one
compiled model, the way CmdStan does. It replaces the v10 split into
StanSample, StanOptimize, StanVariational, StanPathfinder, StanDiagnose
(plus the shared StanBase), and becomes **CmdStan.jl**.

**Name (decided 2026-12-10): CmdStan.jl, version 7.0.0**, in the StanJulia
organization, under the existing package's UUID: the successor of the
deprecated CmdStan.jl 6.6.0. (Before that: CmdstanJ, then CmdStanJ, a new
package.) Stan.jl stays at v10 and its packages get bug fixes only.

## Status (2026-12-09)

| Phase | State | Commit |
|---|---|---|
| 0 skeleton | ✅ done | `5b16a7b` |
| 1 model and compilation | ✅ done | `7081064` |
| 2 running | ✅ done (Windows since 2026-12-10) | `71b0fee` |
| 3 reading results | ✅ done | `230037d` |
| 4 method chaining, `quap` | ✅ done | `5cdc988` |
| 5 migration and release | **in progress**: compatibility layer done (groups 1–7), examples ported, v10 input cases in tests; CI (Linux, macOS, Windows) and docs site done; PosteriorDB regression set done; open: registration (with a first release tag) | |
| 6 later / optional | ✅ `help-all` checks, `stansummary`/`diagnose` on CSV files; BridgeStan disabled | |

436 tests pass against CmdStan 2.40.0, on macOS locally and on Linux (Julia 1
and 1.10) and macOS in CI. The end-to-end tests are skipped when CmdStan is
not found, except on CI, where that is an error. Known issues are collected in section 7.

---

## 1. Where v10 stands

| v10 package     | CmdStan method(s)               | Model type         |
|-----------------|---------------------------------|--------------------|
| StanSample      | sample, generate_quantities     | `SampleModel`      |
| StanOptimize    | optimize                        | `OptimizeModel`    |
| StanVariational | variational                     | `VariationalModel` |
| StanPathfinder  | pathfinder                      | `PathfinderModel`  |
| StanDiagnose    | diagnose                        | `DiagnoseModel`    |
| StanQuap        | optimize + sample (quap)        | (uses both)        |
| —               | **laplace, log_prob: none**     | —                  |
| StanBase/StanIO | compile, JSON I/O, CSV reading  | `CmdStanModels`    |

Problems with this layout:

* **Settings live on the model.** For example, `SampleModel` has about 60
  mutable fields. To run a second method you build and compile a second
  model, and settings carry over between calls in ways that are easy to miss.
* **Code is copied in each package.** Each one has its own `stanmodel/`,
  `stanrun/`, `stansamples/` and `cmdline.jl` with the same structure. There
  are near-identical files too: `reshape.jl` and `convert_a3d.jl` exist in both
  StanSample and StanIO, and `update_model_file.jl` in both StanBase and StanIO.
* **Julia restates CmdStan's defaults.** The constructor copies them, so they
  can drift from what CmdStan actually uses.
* **Coverage is missing.** There is nothing for `laplace` or `log_prob`. The
  optimize → laplace and pathfinder → sample-inits chains have to be wired up
  by hand.
* **Releases ripple.** Each CmdStan release means touching 5–7 packages and
  keeping their compat bounds in step.

## 2. Design principles

1. **Compile once, run any method.** `StanModel` holds only the program,
   the executable path and the working directory.
2. **A method is a value.** `Sample(...)`, `Optimize(...)`, `Laplace(...)` and
   so on are small immutable structs that mirror CmdStan's `method=` tree.
   All runs go through `stan(model, method; data, init, seed, num_chains, ...)`.
3. **CmdStan owns its defaults.** Fields default to `nothing`, and only the
   values a user sets appear on the command line.
4. **Field names are CmdStan's names.** Use `num_warmup` and `adapt_engaged`,
   not invented aliases, so CmdStan's docs apply directly. A compatibility
   shim can keep the v10 spellings (`num_warmups`) for one release with a
   deprecation warning.
5. **Separate the stages.** Compile → build the command (a pure function,
   unit-tested) → run → read results. Each stage can be replaced or tested
   without the others.
6. **Results are typed by method.** `StanResult{Sample}` and
   `StanResult{Optimize}` have their own readers. Table formats (DataFrame,
   NamedTuple, InferenceData, MCMCChains) stay as
   **package extensions**, so the core stays light.
7. **One package and one release cadence**, tracking CmdStan's minor releases.

## 3. Architecture (as built)

```
src/
  CmdStan.jl              module, exports
  cmdstan/home.jl          locate CmdStan, version detection, make command
  model/StanModel.jl       StanModel, compile!, executable cache, stanc --info,
                           check_data, StanModelError
  methods/arguments.jl     StanMethod interface, token helpers,
                           prepare_method / implied_chains hooks
  methods/<method>.jl      Sample, Optimize, Variational, Pathfinder,
                           Laplace, GenerateQuantities, LogProb, Diagnose
  run/output.jl            OutputSettings (refresh, sig_figs, …)
  run/cmdline.jl           cmdline(model, method; …) -> Cmd   (pure)
  run/stan.jl              stan(model, method; …) -> StanResult | StanRun,
                           run ids, chain strategies, logging, stan_json
  results/StanResult.jl    StanResult, StanRunError
  results/variables.jl     StanVariable, parse_variables, extract
  results/csv.jl           read_stan_csv -> StanCSV (data + header metadata)
  results/read.jl          draws, stan_variable(s), table,
                           stan_metadata, metric, stan_summary, …
  chaining.jl              results and Julia values as method inputs
  quap.jl                  quap, QuapResult
ext/
  DataFramesExt.jl         DataFrame(r; nested, warmup)
  MCMCChainsExt.jl         Chains(r)
  InferenceObjectsExt.jl   inferencedata(r; …)
docs/src/                  index, results, chaining, methods/<method>.md
planning_docs/plan.md      this plan
```

Dependencies: JSON, SHA, Scratch, Tables, Random (stdlib). DataFrames,
MCMCChains and InferenceObjects are weak dependencies (extensions).

The method interface (all that is needed to add a CmdStan method):

```julia
struct NewMethod <: StanMethod ... end
method_name(::Type{NewMethod})    = "new_method"
method_args(::NewMethod)          = String[...]   # tokens after method=…
supports_chains(::NewMethod)      = false         # optional
min_cmdstan_version(::NewMethod)  = v"2.xx"       # optional
prepare_method(m::NewMethod, model, base) = m     # optional: write Julia
                                                  # values held by m to files
implied_chains(::NewMethod)       = nothing       # optional: chains fixed by inputs
```

## 4. Phases

### Phase 0: skeleton ✅ (done)
* Package scaffold, `StanModel`, `compile!`, CmdStan discovery and version.
* Config structs for **all 8 methods**, matching the CmdStan 2.40 `help-all` tree.
* `cmdline` (pure) and `stan` (runs one process, native CmdStan `num_chains`).
* `StanResult` carrying the command, return code and file paths.
* Tests: argument generation for every method, plus an end-to-end run of all
  8 methods on one compiled bernoulli model (skipped without CmdStan).

### Phase 1: model and compilation ✅ (done)
* Compiler options on `StanModel`: `stanc_options` (e.g. `--O1`),
  `cpp_options` (make variables such as `STAN_THREADS`, `STAN_OPENCL`) and
  `include_paths`. `STANCFLAGS` goes through the environment, so the
  `STANCFLAGS+=` in CmdStan's `make/local` still applies.
* Executable cache in a Scratch.jl space. Its key covers the source, included
  files, stanc/make options, the CmdStan path and version, and `make/local`.
  The same program in a new `tmpdir` is copied, not rebuilt. `clear_cache()`
  empties it. The executable in `tmpdir` has its key next to it
  (`<exec>.buildkey`): `compile!` keeps it only when the key still matches,
  so changing `stanc_options`, `cpp_options` or an included file rebuilds it
  (until 2026-12-09 this went by file times and needed `force = true`).
  `force = true` deletes the old executable and intermediates first, so make
  really rebuilds.
* `StanModel("path/model.stan")`: the name comes from the file and its folder
  is added to `include_paths`.
* `stanc --info` runs before the C++ build: syntax errors come back fast as
  `StanModelError`, and `model_info(m)` gives data/parameter names, types and
  dimensions.
* `check_data(m, data)`, called by `stan()` unless `check_data = false`,
  reports missing variables, wrong dimensions and non-integer `int` values.
* CmdStan ≥ 2.40 (`MIN_CMDSTAN`), checked by `compile!` and `stan()` with
  an error saying how to upgrade. `min_cmdstan_version(method)` remains as a
  hook for a future method that needs more.
* **Moved to phase 6:** BridgeStan path (the v10 `bridge_path` field), as an
  extension alongside in-process `log_prob`.

Fixed later: a relative `tmpdir` broke compilation (make runs in CmdStan's
folder); it is made absolute.

Not done, by choice: the data check does not look at sizes (`N` vs
`length(y)`) or bounds: CmdStan reports those itself.

### Phase 2: running ✅
* **Unique output names per run.** Each `stan` call claims the next run
  number for `<model>_<method>` in `tmpdir` (under a lock, so concurrent async
  runs never collide). Files are `<model>_<method>_run<k>[_<chain>].csv`.
  `StanResult.run_id` records it. The lock is per Julia session: two
  sessions given the same `tmpdir` could pick the same number (each model
  gets its own new `tmpdir` by default, so this needs a shared one).
* **Chain strategy:** `Sample` runs 4 chains by default, in parallel.
  `chains = :cmdstan` (one process, CmdStan's `num_chains`, with
  `num_threads = num_chains` unless given; the default for executables built
  with `STAN_THREADS`, which is on unless `cpp_options` turns it off) or
  `:processes` (the default without `STAN_THREADS`; one process per chain, run at once, with
  `id = i` and a shared `seed`, each with its own output, diagnostic,
  profile and log file). Data is written once and shared.
* **Per-chain inits:** `init = [nt1, nt2, …]` writes `<base>_init_<i>.json`.
  With `:cmdstan` CmdStan finds those itself from `<base>_init.json`
  (checked: each chain starts at its own init).
* **Logging:** output always goes to a log file (one per process). With
  `show_logging = true` it is also printed by Julia (no external `tee`), and
  with `:processes` each line starts with `chain i: `.
* **Errors:** failed runs throw `StanRunError`, showing the last 20 lines of
  each failed process's log. `throw_on_error = false` returns the
  `StanResult` instead. `StanResult` now has `cmds`, `returncodes`,
  `log_files`, `init_files`, `diagnostic_files` and `profile_files` (vectors).
* **Async:** `stan(...; async = true)` returns a `StanRun`. `fetch` gives the
  result, `kill` cancels every process (`result.cancelled`), and `istaskdone`
  works too.
* **Windows** ✅ (2026-12-10). On GitHub's Windows runner every model started
  from Julia waited forever, while the same model ran from a shell. Julia's
  `bin` folder is first on `PATH` in Julia's environment and has its own
  `libwinpthread-1.dll`; models built by MinGW load that one and hang
  (CmdStan's TBB folder, which its build asks for on `PATH`, was not the
  cause). `cmdstan_cmd` starts every CmdStan program (model runs, `info`,
  `help-all`, `stansummary`, `diagnose`) with the folder of the `g++` that
  builds the models first on `PATH`, then CmdStan's TBB folder, and without
  Julia's `bin` folder. Found with probes on the runner (debug messages,
  `JULIA_DEBUG=CmdStan`, show each build and run with its time). The
  tests pass on Windows in about 6½ minutes.
* **Spaces in paths** (2026-12-09): CmdStan's makefile splits paths at
  spaces. A `tmpdir` or model name with a space is refused with an
  `ArgumentError` (it used to fail as "stanc: too many arguments"). An
  include path with a space, such as the folder of
  `StanModel("My Project/model.stan")`, reaches make through a symlink
  `include_<i>` in `tmpdir`; stanc and the cache key keep the real path.

Notes from phase 2:
* A cached executable keeps the path of the `.stan` file it was built from,
  so CmdStan's error messages can name a file in an older `tmpdir`.
* CmdStan's default `profile_file = profile.csv` lands in the current
  directory for programs with `profile` blocks, unless
  `OutputSettings(profile_file = true)` is set.
* The default `num_chains` was 1 in phase 2; it is now 4 for `Sample`, run in parallel (`5c4847b`, see section 5).

### Phase 3: reading results ✅ (done)
* **Own Stan CSV reader** (`read_stan_csv` → `StanCSV`): header comments
  parsed into a flat config `Dict` (`"sample.adapt.delta" => 0.8`), the
  warmup/draws boundary (`# Adaptation terminated`), step size, inverse
  metric (diag or dense) and timing. No CSV/DataFrames dependency.
* **StanIO's variable logic merged in** (`parse_variables`, `extract`):
  scalars, vectors, matrices (column-major, as in Julia), complex values and
  tuples, including arrays of tuples and nested tuples. Rewritten rather than
  copied: StanIO's tuple extraction had shape problems, and it had no complex
  support. Integers stay `Float64`, as in the CSV.
* **Readers on `StanResult`, the same for every method:** `draws`
  (draws × columns × chains), `column_names`, `stan_variable`/`stan_variables`
  (`(ndraws, dims...)` with chains stacked; the optimum's value for
  `Optimize`), `method_variables` (`__` columns), `stan_metadata`, and `table`
  (a Tables.jl column table, so `DataFrame(result)` works).
  * Per method: `Sample` skips saved warmup unless `warmup = true`;
    `Variational` drops the mean row (`variational_params`); `Optimize` with
    `save_iterations` has one row per iteration; `GenerateQuantities` joins
    the fitted draws with the new quantities; `LogProb` gives an
    `lp__, g_…` table; `Diagnose` gives the gradient comparison table
    (`read_diagnose`).
  * `metric(fit)` reads the `save_metric` JSON files, and `cmdstan_config(r)`
    reads the `save_cmdstan_config` JSON.
* **`stan_summary(fit)`** runs `bin/stansummary` and returns a column table
  (`print = true` also shows its report). CmdStan 2.40's `stansummary` hangs
  on complex columns, so they are removed from copies it reads.
* **Fixed (2026-12-09):** `stan_summary` split `stansummary`'s CSV on every
  comma, so quoted matrix names (`"M[1,2]"`) were cut and their values
  shifted one column. Fields are now split honoring quotes.
* **NamedTuples (core):** `stan_variables(r; by_chain, include_internals)`
  covers v10's `:namedtuple` and `:permuted_namedtuples` (a separate
  `namedtuple` function was dropped: NamedTupleTools exports that name). Integer `__`
  columns are `Int`, and `divergent__` is `Bool` (also in `table`).
* **Extensions:**
  * DataFrames: `DataFrame(r; nested, warmup)`. Flat by default
    (`:dataframe`); `nested = true` gives one column per variable
    (`:nesteddataframe`).
  * MCMCChains: `Chains(r)` with `:parameters` and `:internals` sections.
  * InferenceObjects: `inferencedata(r; log_likelihood_var,
    posterior_predictive_var, predictions_var, include_warmup)`, with ArviZ
    sample_stats names and `warmup_*` groups. Tuples are left out; complex
    variables are split into `_real`/`_imag`, because InferenceObjects
    0.4.17 overflows the stack on complex arrays.
  * **Dropped** (decided): AxisKeys and MonteCarloMeasurements.
* `metadata` was renamed `stan_metadata`: DataFrames exports `metadata`
  (DataAPI), so the two clashed.
* **Not done:** deleting the copies in StanSample (v10 is left as it is,
  so they stay). A pure-Julia ESS/R̂ (later).

### Phase 4: method chaining ✅ (done)
* `Laplace(mode = opt_result)`, also a `NamedTuple`/`Dict` mode. `jacobian`
  follows the optimization unless set; with `save_iterations` the optimum is
  written to JSON.
* `GenerateQuantities(fitted_params = fit)`: one chain per output file in one
  CmdStan process (comma-separated list), `num_chains` set from the inputs.
  Also a `Vector` of paths. Works on Sample, Pathfinder, Laplace and
  Variational draws.
* `init = result`: a different random draw per chain (Pathfinder, Laplace,
  Variational, Sample; reproducible with `seed`), or the optimum of an
  Optimize result. Only the `parameters` are written.
* `LogProb` on a `NamedTuple`/`Dict` (constrained), a `Vector`
  (unconstrained), or a result with draws (one row per draw). A result's
  parameter draws are written to one plain CSV, all chains, chain 1 first
  (2026-12-09; before, only a single-file result was accepted, and CmdStan
  also read its saved warmup rows and Variational's mean row).
* `quap(m; data, init)` → `QuapResult` (`coef`, `names`, `mode`, `vcov`,
  `converged`, `optimize`, `laplace`) on Optimize (`jacobian = false`, the
  rethinking MAP) + Laplace. No Distributions/MonteCarloMeasurements
  dependency. Failures name the mode found and suggest `init`.
* Mechanism: method fields that are files may hold Julia values;
  `prepare_method(method, model, base)` writes them before the command is
  built, and `implied_chains(method)` fixes `num_chains`. `cmdline` alone
  still needs paths.
* **Fixed (phase 0 bug):** JSON input wrote Julia matrices by column, so Stan
  read square matrices transposed (and rejected others). `stan_json` now
  writes arrays by row, complex values as `[re, im]` and tuples as
  `{"1": …, "2": …}`.
* **Fixed (2026-12-09):** `GenerateQuantities` on Variational draws kept the
  mean row (row 1 of the fitted file), so it had 1001 rows and did not line
  up with the Variational result's 1000 draws.
* **Fixed:** a failed run's `StanRunError` was shown twice (once as the cause
  of a `TaskFailedException`).

### Phase 5: migration and release
* **Compatibility layer: a separate package, `CmdStanCompatibilityLayer`**
  (decided 2026-12-08), in `~/.julia/dev/CmdStanCompatibilityLayer`. It
  re-implements the v10 public API (StanBase, StanSample, StanOptimize,
  StanVariational, StanPathfinder, StanDiagnose, StanQuap: about 37 names,
  e.g. `SampleModel`, `stan_sample`, `read_samples(m, :dataframe)`,
  `stan_optimize`, `stan_quap`) on top of CmdStan.jl, with deprecation
  warnings. Users change `using StanSample` (etc.) to
  `using CmdStanCompatibilityLayer`; the rest of their code keeps working.
  This lets existing users and notebooks (SR2StanPluto, ROSStanPluto,
  StatisticalRethinking, StanExampleNotebooks) move step by step.
  Why separate rather than inside CmdStan.jl:
  * it is not light: the v10 packages are ~5,000 lines, `SampleModel` has
    ~54 fields, and `read_samples` has 14 output formats, 5 of which need
    AxisKeys, DimensionalData or MonteCarloMeasurements, which CmdStan.jl
    left out;
  * CmdStan.jl's namespace stays free of the old names (no clashes like
    `metadata`);
  * it can be retired on its own, without a breaking CmdStan.jl release;
  * it is tested against the v10 test suites and notebooks separately.
  Rejected: new major versions of each v10 package as thin shims (seven
  coordinated releases again).
* **Examples: a third package, `CmdStanExamples`** (decided 2026-12-08), in
  `~/.julia/dev/CmdStanExamples`. Stan.jl's examples (the union of
  `Examples/`, `Examples-Stan-Methods/` and the copies under `test/`),
  rewritten for the CmdStan.jl API, each with `@test` checks; its test runner
  (modelled on Stan.jl's) runs every example in its own module and testset,
  logging to `test/logs`. 22 examples, 86 tests, all passing (2026-12-09); three more are
  optional (GLMakie, PosteriorDB, the 32 MB red cards CSV) and were run once
  by hand. PosteriorDB stays out of CmdStan.jl's default tests.
  * The **unchanged v10 scripts** are copied to
    `CmdStanCompatibilityLayer/test/v10/`: they become the compatibility
    layer's acceptance tests: 44 of 59 pass, the rest fail under v10 too,
    use left-out features or need data not in the repo (see the layer's
    plan, group 7).
  * Stan.jl's **input test cases** (InitThetaDict, InitThetaDictArray,
    InitThetaFile, ScalarObs, ZeroLengthArray, MatrixInput,
    Cholesky-factor-cov) are now CmdStan.jl tests (`test/input_cases.jl`).
    NamedArray and Diagnostics only read results, already covered.
  * Two v10 example bugs fixed in the port: `sr2_m14.6` declared
    `array[2] vector[500]` for `array[500] vector[2]` (it never ran; it was
    not in Stan.jl's test list), and `test_LKJ` left `sigma` unbounded.
  * ✅ PosteriorDB regression set (2026-12-09), `test/posteriordb` (own
    project, not part of `Pkg.test()`): real models through every method.
    Each CSV value is checked at its place in `stan_variables`, variables
    have their declared dimensions, the readers agree with `stansummary`,
    Sample means are within 5 MCSE of PosteriorDB's reference draws, GQ copies
    the parameters exactly, LogProb equals `lp__` up to a constant, Diagnose's
    gradient errors are small relative to the gradients. The small set (14
    posteriors, 12 with reference draws, ~760 checks) runs weekly in the
    PosteriorDB workflow; `POSTERIORDB_SET=full` takes every posterior with
    reference draws (61 posteriors, ~2,500 checks, 5 minutes on a laptop
    with built models). Methods that fail because of the model (L-BFGS on
    unscaled data, ADVI, an ODE's finite differences) are listed with the
    reason in `SKIP`. No stored expected values. Found no reading errors;
    found three CmdStan behaviours, in section 7.
* **License** ✅ (2026-12-09): MIT, `LICENSE.md` in all three repos, as
  Stan.jl's (copyright 2018-2026 StanJulia, since code was carried over).
* **Documentation** ✅ (2026-12-09): Documenter site from `docs/src`
  (`docs/make.jl`; `checkdocs = :exports`), published by the Documentation
  workflow to GitHub Pages, https://stanjulia.github.io/CmdStan.jl/ (once
  moved to StanJulia). Pages: home
  with quick start, models and runs, the 8 methods, reading results, method
  chaining and quap, migrating from Stan.jl v10 (including how to install
  the unregistered compatibility layer), API reference. Planned as:
  Documenter site from `docs/src` (method pages, results and
  chaining pages exist), plus a v10 → CmdStan.jl migration guide.
* **CI** ✅ (2026-12-09) for CmdStan.jl and CmdStanExamples: GitHub Actions
  build CmdStan 2.40.0 from the release tarball (cached) and run the tests
  on Linux and macOS (CmdStan.jl: Julia 1 and 1.10; Examples: Julia 1 and
  1.11, weekly too, against CmdStan.jl's latest release). It found two real bugs: SHA's
  compat bound made CmdStan.jl uninstallable on Julia 1.10/1.11, and the
  Examples runner wrote its logs to folders that do not exist on Windows.
  **Windows** was left out until 2026-12-10 (see phase 2): both CI
  workflows now run it too (Julia 1). On Windows CmdStan.jl's tests take
  about 6½ minutes and the 86 example checks about 9.
  Julia minimum stays 1.10, the LTS (decided 2026-12-09).
* Register **CmdStan.jl 7.0.0** in the General registry, as the next version
  of the existing package (UUID `593b3428-…`, last version 6.6.0, repository
  StanJulia/CmdStan.jl). 7.0.0 is the next version AutoMerge accepts. Steps:
  * ✅ Local rename to CmdStan, old UUID, version 7.0.0; all tests pass.
  * ✅ Pushed to StanJulia/CmdStan.jl (2026-12-10): the old code as branch `v6`, both
    histories joined by a merge with the new files, default branch `main`.
  * ✅ The other two repositories renamed CmdStanExamples.jl and
    CmdStanCompatibilityLayer.jl and transferred to StanJulia (2026-12-10).
  * ✅ Registered (2026-12-11), tagged and docs built. For later releases:
    register with `@JuliaRegistrator register` on a commit that does not
    change `.github/workflows/` (GitHub blocks tags and releases from
    `GITHUB_TOKEN` on such commits), with release notes that explain the
    breaking changes. After TagBot's tag, start the docs build by hand:
    `gh workflow run Documentation.yml -R StanJulia/CmdStan.jl --ref v7.0.0`.
  * Close the CmdStanJ registration (JuliaRegistries/General#179877) and
    archive the CmdStanJ repository, with a link to the new one.
  * ✅ Updated StatisticalRethinkingPluto and StatisticalRethinkingPlutoSupport.
* **Skipped for now** (2026-12-09): freeze Stan.jl v10 and its sub-packages
  (StanSample, StanOptimize, …): bug fixes only, and their READMEs point to
  CmdStan.jl. Those repos are not changed in this phase.

### Phase 6: later / optional
* ✅ (2026-12-09) **Method structs checked against `<model> help-all`**
  instead of generated from it: generating would lose `method_args`' rules
  (engine implied by `max_depth`/`int_time`, argument order, `fixed_param`
  checks), the flattened names and the docstrings. There is no argument
  JSON in CmdStan 2.40. `parse_help_all` reads the tree (88 arguments:
  path, type, valid values, default); `cmdstan_arguments(model)` caches it
  per CmdStan installation. Tests:
  * coverage: every argument of a method is a field and every field an
    argument, except `num_chains` (a `stan` keyword) and Diagnose's `test`
    (one value). A CmdStan release that adds or removes an argument fails
    here, naming it;
  * the documented defaults in `docs/src/methods/*.md` equal CmdStan's;
  * every bound's end point is tried on the executable.
  `stan` checks set values against the ranges and choices first
  (`Sample(delta = 1.5)` is an `ArgumentError` naming the field).
  `help-all` is wrong for 7 arguments in 2.40 (`num_samples`, `num_warmup`,
  `init_buffer`, `term_buffer`, `window` and Laplace's `draws` accept 0;
  `delta` rejects 1): `VALID_OVERRIDES` holds CmdStan's actual rules.
* ✅ Standalone tools: `stansummary`, `print`, `diagnose` binaries. Already used
  on results: `stan_summary(fit)` runs `bin/stansummary`,
  `sampler_diagnostics(fit)` runs `bin/diagnose`; `bin/print` is the old,
  deprecated name of `stansummary`. ✅ (2026-12-09) `stan_summary(files)` and
  `stan_summary(file)` run `stansummary` on CSV files that are not a
  `StanResult` of this session (CmdStanPy or cmdstanr runs, files on disk),
  with the same complex-column workaround; `sampler_diagnostics(files)`
  likewise runs the `bin/diagnose` checks on `sample` CSV files. Item done.
* **Disabled** (2026-12-09, not wanted): server-mode / in-process runs
  through BridgeStan, for `log_prob` and gradients without the process cost
  (moved here from phase 1, including the v10 `bridge_path`). `LogProb`
  stays the way to get log densities and gradients.

## 5. Decisions

Settled:

| Topic | Decision |
|---|---|
| Integer variables | `Int` for values declared `int` (also tuple elements), from `stanc --info`, in `stan_variable(s)`, `table`/`DataFrame` and `inferencedata`; `draws`, `Chains` and `variational_params` stay `Float64` |
| NamedTuple layout | draws first: `(ndraws, dims...)`, `by_chain = true` gives `(draws, chains, dims...)`, as CmdStanPy, ArviZ/InferenceObjects and MCMCChains. No `layout` keyword; the compat layer permutes to v10's dims first |
| Default `num_samples` | CmdStan's: 1000 warmup and 1000 draws per chain (method fields default to `nothing`); with 4 chains, 4000 draws, as v10, CmdStanPy and cmdstanr. `quap` keeps `draws = 4000` for its Laplace step, as StanQuap |
| Name | **CmdStan.jl 7.0.0**, the existing package's next major version (decided 2026-12-10). Was planned as a new package, CmdStanJ, but General's name check rejects that as too close to CmdStan, and a registry maintainer suggested reusing the deprecated package's name. Stan.jl stays at v10, bug fixes only, pointing to CmdStan.jl |
| Name clashes | Checked against DataFrames, MCMCChains, StatsBase, Distributions, InferenceObjects, CSV, Base, NamedTupleTools and StatisticalRethinking. `namedtuple` (NamedTupleTools, 37 notebook files) folded into `stan_variables(; include_internals, by_chain)`. `Laplace` (also a Distributions distribution) kept, as CmdStan's method name; docs show `using CmdStan: Laplace` / `CmdStan.Laplace`. `quap` (StatisticalRethinking's `quap(df)`) kept; fixed on StatisticalRethinking's side when it moves to CmdStan.jl |
| Minimum CmdStan | 2.40, one floor (`MIN_CMDSTAN`), the version tested. Below it features break quietly: per-chain `fitted_params` lists (2.37), rank-normalized `stansummary` columns (2.36), `bin/diagnose` percentages (2.37), unconstrained `log_prob` order (2.39), GQ chain ids (2.40). Raised only for a reason |
| Default chains | 4 for `Sample` (as v10, CmdStanPy, cmdstanr), in parallel: `:cmdstan` with `num_threads = num_chains`, or `:processes` for an executable without `STAN_THREADS`. Models build with `STAN_THREADS` unless `cpp_options` says `false`, which now leaves the make variable undefined (CmdStan tests `ifdef`, so `STAN_THREADS=false` used to turn threads on) |
| Result format | `StanResult` + readers + Tables.jl interface; formats via NamedTuples (core) and extensions |
| `adapt_*` naming | flat (`adapt_engaged`, `delta`, …) |
| StanIO | merged into CmdStan.jl (logic rewritten, phase 3) |
| Extensions | DataFrames, MCMCChains, InferenceObjects. AxisKeys and MonteCarloMeasurements dropped |
| `quap` | Optimize (`jacobian = false`) + Laplace, no Distributions dependency |
| Name clash | `metadata` → `stan_metadata` (DataFrames exports `metadata`) |
| v10 compatibility | separate package `CmdStanCompatibilityLayer`, one package for all v10 packages; kept unregistered on GitHub (2026-12-09), the migration guide is the main path |
| Per-chain data | rejected with an `ArgumentError` (v10 took `data = [d1, d2, …]`): chains fit to different data would be pooled as one posterior; use one `stan` call per data set. The compat layer may emulate v10 with separate runs |
| v10 `diagnose(sm)` | `sampler_diagnostics(fit; print = false)`: `bin/diagnose`'s checks as values (per-chain divergences, tree depth hits, E-BFMI; R̂ and ESS flags; `ok`), with CmdStan's thresholds as keywords; `print = true` shows `bin/diagnose`'s report. Not named `diagnose`, to keep it apart from the `Diagnose` method |
| Examples | separate package `CmdStanExamples`; unchanged v10 scripts are the compat layer's tests; v10 input cases are CmdStan.jl tests |

Open:

| Topic | Options | Leaning |
|---|---|---|
| – | none at the moment | |

## 6. Risks

* **Breaking change for a large body of teaching material.** The phase 5
  compatibility layer is required before release, not optional. v10 layouts
  differ in places (e.g. NamedTuple dimension order).
* **CmdStan argument drift.** The per-method structs need updating each
  CmdStan release. The `help-all` tests (phase 6) name every argument that
  was added or removed, every changed rule and every changed default, so a
  new release shows up as failing tests rather than as wrong runs.
* **Result-reading correctness** (array/tuple/complex reshaping). StanIO's
  code was rewritten, not reused, so it has less field use. Unit tests cover
  arrays, matrices, complex and (nested, arrayed) tuples. The PosteriorDB
  regression set (phase 5) checks every value of real models' results, for
  every method; it does not cover complex numbers or tuples, which no
  PosteriorDB model uses.
* **Platforms.** CI covers Linux, macOS and Windows with CmdStan 2.40.
  Windows with Rtools or another MinGW than CmdStan's usual one is not
  tested.

## 7. Known issues and follow-ups

* A cached executable keeps the path of the `.stan` file it was built from,
  so CmdStan's messages can name a file in an older `tmpdir`.
* CmdStan writes `profile.csv` into the current directory for programs with
  `profile` blocks unless `OutputSettings(profile_file = true)` is set.
* `stansummary` (CmdStan 2.40) hangs on complex columns; `stan_summary`
  works around it. Worth reporting upstream.
* `help-all` (CmdStan 2.40) states the wrong valid values for 7 arguments
  (see phase 6); `VALID_OVERRIDES` holds the real rules. Worth reporting
  upstream.
* Draws read back by GQ and LogProb are rounded to CmdStan's 8 significant
  digits, and Stan's constraint checks (simplex sums, unit-vector rows of
  Cholesky correlation factors, tolerance ~1e-8) can then fail: seen with
  CmdStan's own standalone GQ on `dogs_nonhierarchical` and with LogProb on
  `normal_mixture_k` (PosteriorDB). ✅ (2026-12-09) `OutputSettings`
  now defaults to `sig_figs = 18` for every method (CmdStan's default is 8;
  CSV files grow about 1.5 times); `sig_figs = nothing` restores CmdStan's.
  The compatibility layer keeps v10's setting.
* `stansummary` (CmdStan 2.40) gives NaN for every statistic of a column
  with a subnormal draw (below ~2.2e-308), e.g. softmax outputs; CmdStan.jl's
  own readers are right. Worth reporting upstream.
* `Diagnose` runs exit with 1 when a gradient's absolute error is above
  `error` (1e-6), which large gradients reach by rounding alone, so
  `stan(m, Diagnose())` throws `StanRunError`; the table needs
  `throw_on_error = false`. Not in the Diagnose docs yet.
* InferenceObjects 0.4.17 overflows the stack on complex arrays; the
  extension splits them into `_real`/`_imag`.
* `check_data` checks names, dimensions and int-ness, not sizes or bounds
  (by choice: CmdStan reports those).
* Without `init`, `quap` can stop on a parameter bound (Hessian `NaN`); the
  error says so.

Fixed and removed from this list (2026-12-09): spaces in `tmpdir` (now an
error, and include folders with spaces work), an executable kept after its
options changed (now rebuilt by build key), and the v10 tables in the method
pages (done, with the migration guide).
