# CmdstanJ documentation

One compiled `StanModel`, every CmdStan method, all run with
`stan(model, method; data, init, seed, num_chains, ...)`. Needs CmdStan ≥ 2.40.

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

## Results

See [Reading results](results.md).

## Chaining methods

See [Method chaining](chaining.md): results as inputs to other methods, and `quap`.

## Roadmap

The roadmap is [planning_docs/plan.md](../../planning_docs/plan.md) in the repository.
