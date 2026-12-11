# Migrating from Stan.jl v10

Stan.jl v10 split CmdStan's methods over separate packages (StanSample,
StanOptimize, StanVariational, StanPathfinder, StanDiagnose, StanQuap, with
StanBase underneath), each with its own model type. CmdStan.jl is one package:
one `StanModel`, and a method value per CmdStan method.

There are two ways to move:

* **Step by step:** replace `using StanSample` (or any other v10 package) by
  `using CmdStanCompatibilityLayer`. That package implements the v10 API
  on top of CmdStan.jl, so existing scripts and notebooks keep working, with
  deprecation warnings pointing to the CmdStan.jl calls below. It lives at
  [github.com/StanJulia/CmdStanCompatibilityLayer.jl](https://github.com/StanJulia/CmdStanCompatibilityLayer.jl)
  and is not registered, so it is installed from GitHub:

  ```julia
  using Pkg
  Pkg.add(url = "https://github.com/StanJulia/CmdStan.jl")   # until version 7 is registered
  Pkg.add(url = "https://github.com/StanJulia/CmdStanCompatibilityLayer.jl")
  ```

  The first line is needed because Pkg looks up the layer's dependencies in
  the registry; adding the layer alone fails while CmdStan.jl 7 is unregistered.
* **Directly:** rewrite the calls with the tables on this page.
  [CmdStanExamples](https://github.com/StanJulia/CmdStanExamples.jl) has the
  Stan.jl examples rewritten this way.

## The main differences

| v10 | CmdStan.jl |
|---|---|
| A model type per method (`SampleModel`, `OptimizeModel`, …), each compiled | One `StanModel`, compiled once, for every method |
| Settings are fields of the model and stay set between calls | Settings are fields of the method value: `Sample(num_warmup = 500)`. Each call says what it uses |
| Julia restated CmdStan's defaults | Unset fields are not passed: CmdStan's defaults apply |
| `sig_figs = 6` (StanSample) or CmdStan's default | Output saved with full precision, `sig_figs = 18`, so results read back into later runs pass Stan's constraint checks (the compatibility layer keeps v10's setting) |
| Some names were Julia's own (`num_warmups`, `engaged`) | CmdStan's names (`num_warmup`, `adapt_engaged`) |
| `stan_sample(sm; data)` returned a process; results were read from the model | `stan(m, Sample(); data)` returns a `StanResult` with the files and readers |
| Output files were reused by later runs | Every run has its own files (`…_run<k>…`) |
| Arrays in NamedTuples had the draws last | Draws first, as in CmdStanPy, ArviZ and MCMCChains |
| No `laplace`, `log_prob`; chaining by hand | All 8 methods; results are inputs to other methods |

## Model and sampling

```julia
# v10
using StanSample
sm = SampleModel("bernoulli", src)
rc = stan_sample(sm; data, num_samples = 500, num_warmups = 500, delta = 0.9)
df = read_samples(sm, :dataframe)

# CmdStan.jl
using CmdStan, DataFrames
m   = StanModel("bernoulli", src)
fit = stan(m, Sample(num_samples = 500, num_warmup = 500, delta = 0.9); data)
df  = DataFrame(fit)
```

| v10 | CmdStan.jl |
|---|---|
| `SampleModel(name, src)` | `StanModel(name, src)` |
| `SampleModel(...; tmpdir)` | `StanModel(...; tmpdir)` |
| `stan_sample(sm; data, init, seed, num_chains)` | `stan(m, Sample(...); data, init, seed, num_chains)` |
| `num_warmups`, `engaged`, `use_cpp_chains`, `num_julia_chains`, `num_cpp_chains` | `num_warmup`, `adapt_engaged`, `chains = :cmdstan` / `:processes`, `num_chains` |
| `data = [d1, d2, …]` (per chain) | not supported: one `stan` call per data set (`async = true` runs them in parallel) |
| `make_string`, `set_make_string` | `StanModel(...; cpp_options = Dict(...))` |
| `CMDSTAN_HOME`, `set_cmdstan_home!` | `cmdstan_home()`, `set_cmdstan_home!` |
| `available_chains(sm)` | `fit.output_files` |
| `stan_generate_quantities(sm, …)` | `stan(m, GenerateQuantities(fitted_params = fit); data)` |
| `read_summary(sm)`, `stan_summary(sm)` | `stan_summary(fit)` |
| `diagnose(sm)` | `sampler_diagnostics(fit; print = true)` |
| `inferencedata(sm)` | `inferencedata(fit)` (with InferenceObjects loaded) |

### `read_samples` formats

| v10 `read_samples(sm, format)` | CmdStan.jl |
|---|---|
| `:array` | `draws(fit)` (draws × columns × chains) |
| `:dataframe` | `DataFrame(fit)` |
| `:dataframes` | `groupby(DataFrame(fit), :chain)` |
| `:nesteddataframe` | `DataFrame(fit; nested = true)` |
| `:namedtuple` | `stan_variables(fit)` (draws first) |
| `:permuted_namedtuples` | `stan_variables(fit; by_chain = true)` |
| `:table`, `:tables` | `table(fit)` (a Tables.jl column table) |
| `:mcmcchains` | `Chains(fit)` (with MCMCChains loaded) |
| `:keyedarray`, `:dimarray`, `:dimarrays`, `:particles` | not supported (AxisKeys, DimensionalData and MonteCarloMeasurements are not dependencies); the compatibility layer gives an error that says so |

Array shapes in NamedTuples changed: v10 gave `(2, 4000)` for `vector[2] b`,
CmdStan.jl gives `(4000, 2)`. So v10's `mean(nt.b, dims = 2)` becomes
`vec(mean(nt.b; dims = 1))`, and `permutedims(nt.b)` gives the old layout.

`include_internals = true` on `stan_variables` (and the `__` columns in
`DataFrame(fit)`) replaces v10's `include_internals` keyword.

## Other methods

| v10 | CmdStan.jl |
|---|---|
| `OptimizeModel`, `stan_optimize`, `read_optimize` | `stan(m, Optimize(...); data)`, `stan_variables(opt)` (the optimum) |
| `VariationalModel`, `stan_variational`, `read_variational` | `stan(m, Variational(...); data)`, `draws`, `variational_params` (the mean) |
| `PathfinderModel`, `stan_pathfinder`, `read_pathfinder` | `stan(m, Pathfinder(...); data)`, `draws` |
| `DiagnoseModel`, `stan_diagnose`, `read_diagnose` | `stan(m, Diagnose(...); data)`, `table(d)` |
| `stan_quap(sm, om; data)` → `(qm, sm, om)` | `quap(m; data, init)` → `QuapResult` (`coef`, `vcov`, `mode`, …) from Optimize + Laplace instead of NUTS |
| `create_pathfinder_profile_df` | not in CmdStan.jl |

New in CmdStan.jl: `Laplace`, `LogProb` and passing results between methods
(`Laplace(mode = opt)`, `init = pathfinder_fit`, …); see
[Method chaining](chaining.md).
