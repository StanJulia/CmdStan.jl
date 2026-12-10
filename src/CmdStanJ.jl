"""
    CmdStanJ

A single StanJulia package that drives *all* CmdStan methods
(`sample`, `optimize`, `variational`, `pathfinder`, `laplace`,
`generate_quantities`, `log_prob`, `diagnose`) from one compiled model,
the same way CmdStan itself does.

    model = StanModel("bernoulli", stan_source)          # compile once
    fit   = stan(model, Sample(num_samples=500); data)   # any method
    opt   = stan(model, Optimize(jacobian=true); data)

See `planning_docs/plan.md` for the roadmap.
"""
module CmdStanJ

using JSON
using SHA: SHA
using Scratch: @get_scratch!
import Tables
import Random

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
include("methods/argument_tree.jl")

include("run/output.jl")
include("run/cmdline.jl")
include("run/stan.jl")

include("results/StanResult.jl")
include("results/variables.jl")
include("results/csv.jl")
include("results/read.jl")
include("results/diagnostics.jl")

include("chaining.jl")
include("quap.jl")

export
    # CmdStan installation
    cmdstan_home, set_cmdstan_home!, cmdstan_version, cmdstan_arguments, CmdStanArgument,
    # Model
    StanModel, compile!, StanModelError, model_info, build_info, check_data, clear_cache,
    # Methods
    StanMethod, Sample, Optimize, Variational, Pathfinder, Laplace,
    GenerateQuantities, LogProb, Diagnose,
    # Common CmdStan arguments
    OutputSettings,
    # Running
    stan, cmdline,
    # Results
    StanResult, StanRunError, StanRun, method_name,
    # Reading results
    read_stan_csv, StanCSV, StanVariable, parse_variables, read_diagnose,
    draws, column_names, stan_variable, stan_variables, method_variables,
    variational_params, stan_metadata, metric, cmdstan_config, table, stan_summary, sampler_diagnostics,
    # Quadratic approximation
    quap, QuapResult,
    # Implemented by package extensions
    inferencedata

end # module
