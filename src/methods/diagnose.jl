"""
    Diagnose(; epsilon = nothing, error = nothing)

CmdStan `method=diagnose test=gradient`: compare autodiff gradients with
finite differences at the inits.

    d = stan(model, Diagnose(); data, init = (theta = 0.5,))

* `epsilon` (1e-6): finite-difference step; `error` (1e-6): report threshold

Output: a comment-line table in the output CSV.
See `docs/src/methods/diagnose.md`.
"""
Base.@kwdef struct Diagnose <: StanMethod
    epsilon::Union{Nothing,Float64} = nothing
    error::Union{Nothing,Float64} = nothing
end

method_name(::Type{Diagnose}) = "diagnose"

method_args(d::Diagnose) = group("test=gradient", kvs(d, :epsilon, :error))
