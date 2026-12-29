# CmdStan.jl

One compiled `StanModel`, every CmdStan method, all run with
`stan(model, method; data, init, seed, num_chains, ...)`. Needs
[CmdStan](https://mc-stan.org/docs/cmdstan-guide/) ≥ 2.40.

CmdStan.jl replaces the Stan.jl v10 packages (StanSample, StanOptimize,
StanVariational, StanPathfinder, StanDiagnose, StanQuap); see
[Migrating from Stan.jl v10](migration.md). Version 7 is a complete rewrite:
code for CmdStan.jl 6 and earlier does not run on it.

## Quick start

```julia
using CmdStan
ENV["CMDSTAN"] = "/path/to/cmdstan-2.40.0"   # if not set already

src = """
data { int<lower=0> N; array[N] int<lower=0,upper=1> y; }
parameters { real<lower=0,upper=1> theta; }
model { theta ~ beta(1, 1); y ~ bernoulli(theta); }
"""
data = (N = 10, y = [0, 1, 0, 0, 0, 0, 0, 0, 0, 1])

m   = StanModel("bernoulli", src)        # compile once
fit = stan(m, Sample(); data, seed = 1)  # 4 chains in parallel
stan_variable(fit, :theta)               # 4000 draws
stan_summary(fit)

opt = stan(m, Optimize(); data)          # same model, another method
lap = stan(m, Laplace(mode = opt); data) # a result as input
```

## Methods

| Method | CmdStan | Use it for |
|---|---|---|
| [`Sample`](methods/sample.md) | `sample` | Full posterior via MCMC (NUTS) |
| [`Optimize`](methods/optimize.md) | `optimize` | Posterior mode (MAP) or MLE |
| [`Laplace`](methods/laplace.md) | `laplace` | Normal approximation around a mode |
| [`Pathfinder`](methods/pathfinder.md) | `pathfinder` | Fast variational approximation; inits for sampling |
| [`Variational`](methods/variational.md) | `variational` | ADVI (meanfield / fullrank) |
| [`GenerateQuantities`](methods/generate_quantities.md) | `generate_quantities` | Generated quantities on existing draws |
| [`LogProb`](methods/log_prob.md) | `log_prob` | Log density and gradient at given values |
| [`Diagnose`](methods/diagnose.md) | `diagnose` | Check gradients against finite differences |

## Guide

* [Models and runs](model.md): CmdStan, `StanModel`, compilation, `stan` and its options.
* [Reading results](results.md): draws, variables, tables, summaries, DataFrames,
  MCMCChains and InferenceObjects.
* [Method chaining and quap](chaining.md): results as inputs to other methods.
* [API reference](api.md).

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

The roadmap is
[planning_docs/plan.md](https://github.com/StanJulia/CmdStan.jl/blob/main/planning_docs/plan.md)
in the repository.
