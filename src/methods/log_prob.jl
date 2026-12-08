"""
    LogProb(; constrained_params | unconstrained_params, jacobian = nothing)

CmdStan `method=log_prob`: log density (up to a constant) and gradient at the
parameter values in a JSON file. Set exactly one of the two files:
`constrained_params` holds named values (`{"theta": 0.3}`);
`unconstrained_params` holds one flat array (`{"params_r": [-0.847]}`).

    lp = stan(model, LogProb(constrained_params = "theta.json"); data)

* `jacobian` (true)

Output: `lp__`, `g_…` (gradient with respect to the unconstrained parameters).
See `docs/src/methods/log_prob.md`.
"""
Base.@kwdef struct LogProb <: StanMethod
    unconstrained_params::Union{Nothing,String} = nothing
    constrained_params::Union{Nothing,String} = nothing
    jacobian::Union{Nothing,Bool} = nothing
end

method_name(::LogProb) = "log_prob"

function method_args(l::LogProb)
    (l.unconstrained_params === nothing) ⊻ (l.constrained_params === nothing) ||
        throw(ArgumentError("LogProb: set exactly one of unconstrained_params / constrained_params"))
    kvs(l, :unconstrained_params, :constrained_params, :jacobian)
end

min_cmdstan_version(::LogProb) = v"2.31.0"
