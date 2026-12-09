"""
    StanMethod

Supertype of all CmdStan method configurations. Each subtype mirrors one
branch of CmdStan's `method=` argument tree (see `<model> help-all`).

Every field defaults to `nothing`, meaning "not passed, CmdStan's own default
applies". Only fields that were set end up on the command line, so defaults
stay owned by CmdStan instead of being copied into Julia.

To add a method, define a subtype plus:
* `method_name(::Type{T})::String`: the CmdStan name, e.g. `"sample"`
* `method_args(::T)::Vector{String}`: tokens after `method=<name>`
* optionally `supports_chains(::T)`, `min_cmdstan_version(::T)`
"""
abstract type StanMethod end

"""
    method_name(method) -> String
    method_name(T::Type{<:StanMethod}) -> String
    method_name(result::StanResult) -> String

CmdStan's name for a method (`"sample"`, `"optimize"`, …), as in
`method=<name>` and the output file names.
"""
method_name(m::StanMethod) = method_name(typeof(m))
method_name(T::Type{<:StanMethod}) = error("method_name not implemented for $T")
method_args(m::StanMethod) = error("method_args not implemented for $(typeof(m))")

"Whether CmdStan's `num_chains` applies to this method (only sample, generate_quantities)."
supports_chains(::StanMethod) = false

"""
Lowest CmdStan version supporting this method: [`MIN_CMDSTAN`](@ref) unless a
method needs a newer one.
"""
min_cmdstan_version(::StanMethod) = MIN_CMDSTAN

# --- helpers to turn Julia values into CmdStan tokens ---------------------

cmdstan_value(x::Bool) = x ? "1" : "0"
cmdstan_value(x::Symbol) = String(x)
cmdstan_value(x) = string(x)

"`name=value` or nothing when `value === nothing`."
kv(name, ::Nothing) = String[]
kv(name, value) = ["$(name)=$(cmdstan_value(value))"]

"Collect `name=value` tokens for the listed fields of `obj` that are set."
function kvs(obj, fields...)
    out = String[]
    for f in fields
        append!(out, kv(f, getfield(obj, f)))
    end
    out
end

"Add a sub-argument header (e.g. `adapt`) only when one of its args is set."
group(header::String, args::Vector{String}) = isempty(args) ? String[] : [header; args]

# File arguments (Laplace mode, GenerateQuantities fitted_params, LogProb
# params) may hold Julia values; `stan` turns them into files first
# (`prepare_method`). `cmdline` alone accepts paths only.
input_path(::Nothing, field) = nothing
input_path(x::AbstractString, field) = String(x)
input_path(x, field) = throw(ArgumentError(
    "`$field` holds a $(typeof(x)); stan() writes that to a file, but cmdline() needs a path"))

"""
    prepare_method(method, model, base) -> StanMethod

Hook run by `stan` before building the command: write Julia values held by
the method (results, NamedTuples, vectors) to files under `base` and return a
method holding paths. The default returns the method unchanged.
"""
prepare_method(m::StanMethod, model, base) = m

"Number of chains a method's inputs fix (e.g. GenerateQuantities files), or `nothing`."
implied_chains(::StanMethod) = nothing
