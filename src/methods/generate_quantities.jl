"""
    GenerateQuantities(; fitted_params)

CmdStan `method=generate_quantities`: run the generated quantities block on
existing draws. `fitted_params` is one of:

* a result with draws (`Sample`, `Pathfinder`, `Laplace`, `Variational`):
  one chain per output file of that result, run by one CmdStan process
* a `Vector` of Stan CSV paths, one per chain
* a Stan CSV path, or a comma-separated list of them

`stan` sets `num_chains` to the number of files.

    fit = stan(model, Sample(); data, num_chains = 4)
    gq  = stan(model, GenerateQuantities(fitted_params = fit); data)

Output: one CSV per chain with only the generated quantities, row-aligned
with the input draws. The readers join them with the fitted draws. See `docs/src/methods/generate_quantities.md`.
"""
Base.@kwdef struct GenerateQuantities <: StanMethod
    fitted_params::Any
end

method_name(::Type{GenerateQuantities}) = "generate_quantities"
supports_chains(::GenerateQuantities) = true

method_args(g::GenerateQuantities) = kv(:fitted_params, input_path(g.fitted_params, "fitted_params"))
