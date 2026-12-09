# LogProb: log density and gradient

`LogProb` runs CmdStan's `method=log_prob`. It evaluates the model's log
density, up to a constant, and its gradient at given parameter values. Use it
to check a model, compare parameter values, or pass gradients to tools
outside Stan.

The examples use the bernoulli model `m` and `data` from the
[Sample page](sample.md).

```julia
lp = stan(m, LogProb(constrained_params = (theta = 0.3,)); data)
table(lp)        # (chain, draw, lp__, g_theta)
```

## Settings

Set **exactly one** of the two. Setting neither or both raises an
`ArgumentError`.

| Field | CmdStan default | Meaning |
|---|---|---|
| `constrained_params` | — | Values on their natural (constrained) scale: a `NamedTuple`/`Dict`, a JSON file, or draws: a result (one row per draw of `draws(result)`, all chains, chain 1 first, no saved warmup) or a Stan CSV (CmdStan reads every row, warmup included) |
| `unconstrained_params` | — | A `Vector` of all unconstrained values in declaration order, or a JSON file `{"params_r": [...]}` |
| `jacobian` | true | Include the Jacobian of the constraining transforms |

## Output

`lp.output_files[1]` has columns `lp__`, then one gradient column per
unconstrained parameter (e.g. `g_theta`). The gradient is always taken with
respect to the **unconstrained** parameters, even when you pass constrained
values.

Use `jacobian = true` (the default) for the density that sampling targets,
and `false` for the one that `Optimize()` maximizes as an MLE.

`LogProb` does not support `num_chains`.

## Examples

```julia
# Without the Jacobian adjustment
stan(m, LogProb(constrained_params = (theta = 0.3,), jacobian = false); data)

# Unconstrained input: a flat `params_r` array, not named values.
# theta = 0.3 is logit(0.3) ≈ -0.8473 on the unconstrained scale.
stan(m, LogProb(unconstrained_params = [-0.8473]); data)

# lp and gradient at every Pathfinder draw
pf = stan(m, Pathfinder(); data)
stan(m, LogProb(constrained_params = pf); data)
```

## Differences from v10

v10 has no `log_prob` support.
