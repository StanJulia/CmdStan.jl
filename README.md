# CmdStan.jl

| **Project Status** | **Documentation** | **Build Status** |
|:---:|:---:|:---:|
| ![][project-status-img] | [![][docs-stable-img]][docs-stable-url] [![][docs-dev-img]][docs-dev-url] | [![][CI-build]][CI-url] [![][codecov-img]][codecov-url] |

[project-status-img]: https://img.shields.io/badge/lifecycle-active-green.svg

[docs-stable-img]: https://img.shields.io/badge/docs-stable-blue.svg
[docs-stable-url]: https://stanjulia.github.io/CmdStan.jl/stable

[docs-dev-img]: https://img.shields.io/badge/docs-dev-blue.svg
[docs-dev-url]: https://stanjulia.github.io/CmdStan.jl/dev

[CI-build]: https://github.com/StanJulia/CmdStan.jl/actions/workflows/CI.yml/badge.svg?branch=main
[CI-url]: https://github.com/StanJulia/CmdStan.jl/actions/workflows/CI.yml

[codecov-img]: https://codecov.io/gh/StanJulia/CmdStan.jl/branch/main/graph/badge.svg
[codecov-url]: https://codecov.io/gh/StanJulia/CmdStan.jl

One package that runs every CmdStan method (`sample`, `optimize`,
`variational`, `pathfinder`, `laplace`, `generate_quantities`, `log_prob`,
`diagnose`) on one compiled model. It succeeds Stan.jl v10 and its packages
(StanSample, StanOptimize, StanVariational, StanPathfinder, StanDiagnose,
StanQuap), which stay available for existing code.

**Version 7 is a complete rewrite**, with a different API from CmdStan.jl 6 and
earlier. Code for those versions does not run on 7; to stay on 6, add
`CmdStan = "6"` to the `[compat]` section of your Project.toml, or run
`Pkg.add(name = "CmdStan", version = "6")`.

## Installation

CmdStan.jl needs Julia 1.10 or later. It is registered, so install it with:

```julia
using Pkg
Pkg.add("CmdStan")
```

It also needs CmdStan 2.40 or later, which is installed separately: see
[CmdStan's installation guide](https://mc-stan.org/docs/cmdstan-guide/installation.html).
Tell CmdStan.jl where it is, for example in `~/.julia/config/startup.jl`:

```julia
ENV["CMDSTAN"] = "/path/to/cmdstan-2.40.0"
```

`JULIA_CMDSTAN_HOME` and `CMDSTAN_HOME` work too. To set the folder for one
session only, call `set_cmdstan_home!("/path/to/cmdstan-2.40.0")`.

## Quick start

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

The [documentation][docs-stable-url] describes every method and its options.
Moving from Stan.jl v10? See the
[migration guide](https://stanjulia.github.io/CmdStan.jl/stable/migration/).

## Example and notebook projects

These projects are not registered, so clone the one you want; its README explains how to
set it up.

| Repository or organization | Contains |
|---|---|
| [CmdStanExamples.jl](https://github.com/StanJulia/CmdStanExamples.jl) | the Stan.jl examples, rewritten for CmdStan.jl: plain Julia scripts for all methods |
| [CmdStanExamplesPluto.jl](https://github.com/StanJulia/CmdStanExamplesPluto.jl) | Pluto notebooks for the CmdStanExamples.jl examples, with plots; needs CmdStanExamples.jl cloned next to it |
| [StatisticalRethinkingJulia](https://github.com/StatisticalRethinkingJulia) | Pluto notebooks for *Statistical Rethinking* (2nd edition) |
| [RegressionAndOtherStoriesJulia](https://github.com/RegressionAndOtherStoriesJulia) | Pluto notebooks for *Regression and Other Stories* |
| [ARMModelingJulia](https://github.com/ARMModelingJulia) | Pluto notebooks for *Data Analysis Using Regression and Multilevel/Hierarchical Models* |
| [BayesianWorkflowCmdStanJulia](https://github.com/BayesianWorkflowCmdStanJulia) | Pluto notebooks for *Bayesian Workflow* |

The last four are GitHub organizations, one per book. Each has three sets of
notebooks, one per sampler, covering all chapters that have models to run:

* `…CmdStanPluto.jl` uses CmdStan.jl. Its results were checked against the book or
  its R code.
* `…DHMCPluto.jl` uses [DynamicHMC.jl](https://github.com/tpapp/DynamicHMC.jl), and
  `…TuringPluto.jl` uses [Turing.jl](https://github.com/TuringLang/Turing.jl). Most of
  these notebooks show the CmdStan model first and then its translation for the
  sampler. Their results were checked against those of the CmdStan notebooks.

Each repository's `docs/Todo.md` lists the differences and what was left out.

## License

MIT, see [LICENSE.md](LICENSE.md).
