"""
    QuapResult

Quadratic (Laplace) approximation of a posterior, from [`quap`](@ref).

* `coef`: the posterior mode (MAP) of each parameter, shaped as declared
* `names`: flattened parameter names (`"theta"`, `"b.1"`, …), the order of
  `mode` and `vcov`
* `mode`: the MAP as one vector
* `vcov`: covariance of the approximation (from the Laplace draws, around the mode)
* `converged`: whether the optimizer reported normal termination
* `optimize`, `laplace`: the two `StanResult`s, e.g. `DataFrame(q.laplace)`
  for the draws
"""
struct QuapResult
    coef::NamedTuple
    names::Vector{String}
    mode::Vector{Float64}
    vcov::Matrix{Float64}
    converged::Bool
    optimize::StanResult
    laplace::StanResult
end

"""
    quap(model::StanModel; data, init = nothing, seed = nothing,
         draws = 4000, jacobian = false, kwargs...) -> QuapResult
    quap(name, source; kwargs...)

Quadratic approximation of the posterior, as `quap` in Statistical
Rethinking: the mode from `Optimize`, then CmdStan's `Laplace` method at that
mode. This replaces StanQuap.jl, which sampled with NUTS to get the covariance.

`jacobian = false` (default) gives the MAP on the constrained scale, as
rethinking does. `jacobian = true` gives the mode of the unconstrained
density instead. Other keywords (e.g. `show_logging`) go to both `stan`
calls.

As in rethinking, starting values (`init`) often matter: from CmdStan's
random start, L-BFGS can stop on the boundary of a bounded parameter, where
the Hessian cannot be computed.
"""
function quap(model::StanModel; data = nothing, init = nothing, seed = nothing,
        draws::Int = 4000, jacobian::Bool = false, kwargs...)
    opt = stan(model, Optimize(; jacobian); data, init, seed, kwargs...)
    lap = stan(model, Laplace(mode = opt, draws = draws); data, seed,
               kwargs..., throw_on_error = false)
    success(lap) || throw(StanRunError(lap, CmdstanJ.run_error(lap).message *
        "\n\nHint: the mode found was " * string(stan_variables(opt)) *
        ". If it is on a boundary of a constrained parameter, pass starting " *
        "values with `init`, or try `jacobian = true`."))

    # Declaration order, as in the CSV.
    pset = Set(parameter_names(model))
    params = [v.name for v in stan_csvs(opt)[1].variables if v.name in pset]
    names = filter(c -> base_name(c) in params, column_names(lap))
    opt_cols = indexin(names, column_names(opt))
    lap_cols = indexin(names, column_names(lap))
    mode = CmdstanJ.draws(opt)[end, opt_cols, 1]
    X = CmdstanJ.draws(lap)[:, lap_cols, 1]
    D = X .- mode'
    vcov = (D' * D) ./ (size(X, 1) - 1)

    converged = any(m -> occursin("terminated normally", m), stan_csvs(opt)[1].messages)
    coef = NamedTuple{Tuple(Symbol.(params))}(Tuple(stan_variable(opt, p) for p in params))
    QuapResult(coef, names, mode, vcov, converged, opt, lap)
end

quap(name::AbstractString, source::AbstractString; kwargs...) =
    quap(StanModel(name, source); kwargs...)

function Base.show(io::IO, q::QuapResult)
    sd = sqrt.(max.(0, [q.vcov[i, i] for i in eachindex(q.names)]))
    println(io, "QuapResult (", q.converged ? "converged" : "NOT converged", ")")
    w = maximum(length, q.names; init = 4)
    println(io, "  ", rpad("", w), "   ", lpad("mode", 10), "  ", lpad("sd", 10))
    for (n, m, s) in zip(q.names, q.mode, sd)
        println(io, "  ", rpad(n, w), "   ", lpad(string(round(m; sigdigits = 4)), 10),
                "  ", lpad(string(round(s; sigdigits = 4)), 10))
    end
end
