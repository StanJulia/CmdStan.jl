# CmdStan.jl

One package that runs every CmdStan method (`sample`, `optimize`,
`variational`, `pathfinder`, `laplace`, `generate_quantities`, `log_prob`,
`diagnose`) on one compiled model. It succeeds Stan.jl v10 and its packages
(StanSample, StanOptimize, StanVariational, StanPathfinder, StanDiagnose,
StanQuap), which stay available for existing code.

**Version 7 is a complete rewrite**, with a different API from CmdStan.jl 6 and
earlier. Code for those versions does not run on 7; to stay on 6, add
`CmdStan = "6"` to the `[compat]` section of your Project.toml, or run
`Pkg.add(name = "CmdStan", version = "6")`.

```julia
using CmdStan

src = """
data { int<lower=0> N; array[N] int<lower=0,upper=1> y; }
parameters { real<lower=0,upper=1> theta; }
model { theta ~ beta(1, 1); y ~ bernoulli(theta); }
"""
data = (N = 10, y = [0, 1, 0, 0, 0, 0, 0, 0, 0, 1])

m   = StanModel("bernoulli", src)                       # compile once
fit = stan(m, Sample(num_samples = 500); data)        # 4 chains, in parallel
opt = stan(m, Optimize(jacobian = true); data)
lap = stan(m, Laplace(mode = opt, draws = 1000); data)
pf  = stan(m, Pathfinder(num_paths = 4); data)

cmdline(m, Sample(delta = 0.95))   # inspect the command without running it

m2 = StanModel("models/eight_schools.stan";       # from a file; its folder is
               stanc_options = ["--O1"],          # an #include path
               cpp_options = Dict("STAN_OPENCL" => true))
model_info(m2)["inputs"]                          # data names, types, dimensions
```

Compiled executables are cached, so the same program is not rebuilt in a new
session (`clear_cache()` empties the cache). `stan` checks `data` against the
program's `data` block before CmdStan starts.

Requires CmdStan ≥ 2.40, found from `ENV["CMDSTAN"]`/`ENV["JULIA_CMDSTAN_HOME"]` or set
with `set_cmdstan_home!`.

`Sample` runs 4 chains by default, in parallel: in one CmdStan process with
`num_threads = num_chains` (models are built with `STAN_THREADS`), or one
process per chain (`chains = :processes`, also the fallback for a model built
without threads). Runs take per-chain inits
(`init = [nt1, nt2, …]`), and run in the background (`async = true`, then
`fetch` or `kill`). A failed run throws a `StanRunError` that shows CmdStan's
output.

Results read straight into Julia:

```julia
draws(fit)                 # draws × columns × chains
stan_variable(fit, :theta) # shaped as declared, chains stacked
stan_variables(opt)        # optimum values as a NamedTuple
stan_variables(fit; include_internals = true, by_chain = true)  # with __ columns, per chain
stan_summary(fit)          # CmdStan's stansummary as a table
sampler_diagnostics(fit)   # bin/diagnose's checks as values; .ok is the verdict

DataFrame(fit; nested = true)   # using DataFrames
Chains(fit)                     # using MCMCChains
inferencedata(fit)              # using InferenceObjects
```

Results feed other methods: `Laplace(mode = opt)`,
`GenerateQuantities(fitted_params = fit)`, `init = pathfinder_result`,
`LogProb(constrained_params = (theta = 0.3,))`, and `quap(m; data)` (Optimize
+ Laplace, replacing StanQuap.jl). See [docs/src/chaining.md](docs/src/chaining.md).

Status: **phase 4** (method chaining) done; phase 5 (migration) in progress. CI runs on Linux, macOS and Windows. See [planning_docs/plan.md](planning_docs/plan.md); method help is in [docs/src/methods](docs/src/methods). Worked examples are in the CmdStanExamples package.

## License

MIT, see [LICENSE.md](LICENSE.md).
