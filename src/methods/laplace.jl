"""
    Laplace(; mode, kwargs...)

CmdStan `method=laplace`: draws from a normal approximation at a mode.
`mode` (required) is an `Optimize` output CSV or a JSON file of constrained values.

    opt = stan(model, Optimize(jacobian = true); data)
    lap = stan(model, Laplace(mode = opt.output_files[1]); data)

* `jacobian` (true): match the `jacobian` used to find the mode
* `draws` (1000), `calculate_lp` (true)

Output: `log_p__`, `log_q__` + all variables, one row per draw.
See `docs/src/methods/laplace.md`.
"""
Base.@kwdef struct Laplace <: StanMethod
    mode::String
    jacobian::Union{Nothing,Bool} = nothing
    draws::Union{Nothing,Int} = nothing
    calculate_lp::Union{Nothing,Bool} = nothing
end

method_name(::Laplace) = "laplace"

method_args(l::Laplace) = kvs(l, :mode, :jacobian, :draws, :calculate_lp)

min_cmdstan_version(::Laplace) = v"2.32.0"
