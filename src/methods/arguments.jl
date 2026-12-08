"""
    StanMethod

Supertype of all CmdStan method configurations. Each subtype mirrors one
branch of CmdStan's `method=` argument tree (see `<model> help-all`).

Every field defaults to `nothing`, meaning "not passed, CmdStan's own default
applies". Only fields that were set end up on the command line, so defaults
stay owned by CmdStan instead of being copied into Julia.

To add a method, define a subtype plus:
* `method_name(::T)::String`: the CmdStan name, e.g. `"sample"`
* `method_args(::T)::Vector{String}`: tokens after `method=<name>`
* optionally `supports_chains(::T)`, `min_cmdstan_version(::T)`
"""
abstract type StanMethod end

method_name(m::StanMethod) = error("method_name not implemented for $(typeof(m))")
method_args(m::StanMethod) = error("method_args not implemented for $(typeof(m))")

"Whether CmdStan's `num_chains` applies to this method (only sample, generate_quantities)."
supports_chains(::StanMethod) = false

"Lowest CmdStan version supporting this method (2.28 added `num_chains`)."
min_cmdstan_version(::StanMethod) = v"2.28.0"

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
