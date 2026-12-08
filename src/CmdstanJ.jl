"""
    CmdstanJ

Prototype of a single StanJulia package that drives *all* CmdStan methods
(`sample`, `optimize`, `variational`, `pathfinder`, `laplace`,
`generate_quantities`, `log_prob`, `diagnose`) from one compiled model,
the same way CmdStan itself does.

    model = StanModel("bernoulli", stan_source)          # compile once
    fit   = stan(model, Sample(num_samples=500); data)   # any method
    opt   = stan(model, Optimize(jacobian=true); data)

See `docs/src/plan.md` for the roadmap.
"""
module CmdstanJ

using JSON
using SHA: SHA
using Scratch: @get_scratch!

include("cmdstan/home.jl")
include("model/StanModel.jl")

include("methods/arguments.jl")
include("methods/sample.jl")
include("methods/optimize.jl")
include("methods/variational.jl")
include("methods/pathfinder.jl")
include("methods/laplace.jl")
include("methods/generate_quantities.jl")
include("methods/log_prob.jl")
include("methods/diagnose.jl")

include("run/output.jl")
include("run/cmdline.jl")
include("run/stan.jl")

include("results/StanResult.jl")

export
    # CmdStan installation
    cmdstan_home, set_cmdstan_home!, cmdstan_version,
    # Model
    StanModel, compile!, StanModelError, model_info, check_data, clear_cache,
    # Methods
    StanMethod, Sample, Optimize, Variational, Pathfinder, Laplace,
    GenerateQuantities, LogProb, Diagnose,
    # Common CmdStan arguments
    OutputSettings,
    # Running
    stan, cmdline,
    # Results
    StanResult, StanRunError, StanRun, method_name

end # module
