"""
    GenerateQuantities(; fitted_params)

CmdStan `method=generate_quantities`: run the generated quantities block on
existing draws. `fitted_params` is a Stan CSV, or a comma-separated list of
one CSV per chain (pass a matching `num_chains` to `stan`).

    gq = stan(model, GenerateQuantities(fitted_params = join(fit.output_files, ","));
              data, num_chains = length(fit.output_files))

Output: one CSV per chain with only the generated quantities, row-aligned
with the input draws. See `docs/src/methods/generate_quantities.md`.
"""
Base.@kwdef struct GenerateQuantities <: StanMethod
    fitted_params::String
end

method_name(::GenerateQuantities) = "generate_quantities"
supports_chains(::GenerateQuantities) = true

method_args(g::GenerateQuantities) = kv(:fitted_params, g.fitted_params)
