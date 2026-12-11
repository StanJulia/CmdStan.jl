# Models and runs

## CmdStan

CmdStan.jl drives an installed [CmdStan](https://mc-stan.org/docs/cmdstan-guide/)
(≥ 2.40). Tell it where CmdStan is with an environment variable, or for one
session with `set_cmdstan_home!`:

```julia
ENV["CMDSTAN"] = "/path/to/cmdstan-2.40.0"   # or JULIA_CMDSTAN_HOME, CMDSTAN_HOME
set_cmdstan_home!("/path/to/cmdstan-2.40.0")

cmdstan_home()      # the directory in use
cmdstan_version()   # v"2.40.0"
```

An older CmdStan gives an error that says how to upgrade.

## StanModel

A `StanModel` is a Stan program, compiled once, that every method can use.
It holds no method settings: those are in the method value passed to `stan`.

```julia
m = StanModel("bernoulli", src)          # program text
m = StanModel("models/bernoulli.stan")   # a file: name from the file,
                                         # its folder searched by #include
```

| Keyword | Default | Meaning |
|---|---|---|
| `tmpdir` | a new temporary folder | where the `.stan` file, executable and output files go |
| `compile` | `true` | compile now; otherwise `stan` compiles on first use |
| `stanc_options` | `String[]` | extra stanc3 flags, e.g. `["--O1"]` (added to `STANCFLAGS` from CmdStan's `make/local`) |
| `cpp_options` | `Dict()` | make variables, e.g. `Dict("STAN_OPENCL" => true)`. `STAN_THREADS` is on unless set to `false` |
| `include_paths` | `String[]` | folders searched by `#include` |
| `cache` | `true` | reuse an executable built before from the same program and options |

`model_info(m)` gives the program's data, parameters, transformed parameters
and generated quantities (names, types, dimensions), from `stanc --info`.
`build_info(m)` says how the executable was built (Stan version, threads,
OpenCL, MPI).

### Compilation

* The program is checked with `stanc --info` first, so syntax and type errors
  come back as a `StanModelError` within a second, before the C++ build.
* Executables are cached (in a Scratch.jl space). The key covers the program,
  included files, stanc and make options, the CmdStan installation and its
  `make/local`. The same program in a new `tmpdir` is copied, not rebuilt.
  `clear_cache()` empties the cache.
* `compile!(m)` rebuilds only when something in that key changed, for
  example after `m.stanc_options = ["--O1"]`. `compile!(m; force = true)`
  always rebuilds.
* CmdStan's makefile cannot handle spaces in paths: a `tmpdir` or model name
  with a space is refused. Include folders with spaces work (CmdStan.jl links
  to them from `tmpdir`).

### Data checks

`stan` checks `data` against the program's `data` block before CmdStan
starts (`check_data = false` turns this off; `check_data(m, data)` runs it on
its own). It reports missing variables, wrong numbers of dimensions and
non-integer values for `int`. Sizes and bounds are left to CmdStan, which
reports them clearly.

## Running: `stan`

```julia
fit = stan(m, Sample(); data, seed = 1)            # Sample() is the default method
opt = stan(m, Optimize(jacobian = true); data)
```

| Keyword | Meaning |
|---|---|
| `data` | `NamedTuple`/`Dict` (written to JSON) or a JSON file path. One data set for all chains |
| `init` | same forms as `data`; a number (uniform init radius); a `Vector` with one entry per chain; or an earlier result (see [Method chaining](chaining.md)) |
| `seed` | random seed |
| `num_chains` | chains for `Sample` (default 4); `GenerateQuantities` takes them from its inputs |
| `chains` | `:cmdstan` (one CmdStan process with threads, the default when the model has `STAN_THREADS`) or `:processes` (one process per chain) |
| `num_threads` | C++ threads per process (default `num_chains` with `:cmdstan`); also used by `reduce_sum` and `map_rect` |
| `output` | `OutputSettings(refresh, sig_figs, save_cmdstan_config, diagnostic_file, profile_file)`; `sig_figs` defaults to 18 (full precision), see [`OutputSettings`](@ref) |
| `show_logging` | also print CmdStan's output |
| `check_data` | check `data` first (default `true`) |
| `async` | return a `StanRun` at once (see below) |
| `throw_on_error` | throw a `StanRunError` when CmdStan fails (default `true`) |

`cmdline(m, method; ...)` shows the CmdStan command without running it.

### Checked settings

Before CmdStan starts, the values set in the method are checked against
CmdStan's own rules, read from the executable's `help-all`
(`cmdstan_arguments(m)` returns that argument tree):

```julia
stan(m, Sample(delta = 1.5); data)
# ArgumentError: Sample: delta = 1.5 is not valid for CmdStan's
# method.sample.adapt.delta: valid values are 0.1 <= delta < 1
```

Ranges and choices (`metric = :dense_e`, `algorithm = :lbfgs`) are checked;
files are left to CmdStan. Where `help-all` states a rule that CmdStan itself
does not apply (for example it says `0 < num_samples`, but 0 is accepted),
CmdStan.jl follows CmdStan.

### Files

Each call gets the next run number for its model and method, so results are
never overwritten. Files in `m.tmpdir` are named
`<model>_<method>_run<k>[_<chain>]`: the output CSVs, the data and init
JSON files, a log file per process, and diagnostic or profile files when
asked for. The `StanResult` lists them (`output_files`, `log_files`,
`data_file`, `init_files`, `diagnostic_files`, `profile_files`) together with
the commands (`cmds`) and return codes.

### Errors

A failed run throws a `StanRunError` that shows the last 20 lines of each
failed process's log. With `throw_on_error = false` the `StanResult` is
returned instead; check it with `success(fit)`.

### Running in the background

```julia
job = stan(m, Sample(); data, async = true)   # a StanRun
istaskdone(job)
fit = fetch(job)        # waits; throws StanRunError on failure
kill(job)               # stops every CmdStan process of the run

# Several data sets in parallel, one run each:
fits = fetch.([stan(m; data = d, async = true) for d in datasets])
```
