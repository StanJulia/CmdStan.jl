# Build:  julia --project=docs -e 'using Pkg; Pkg.instantiate()'
#         julia --project=docs docs/make.jl
# The pages use no @example blocks, so building needs no CmdStan.
using Documenter, CmdStan
using DataFrames, MCMCChains, InferenceObjects   # load the extensions' methods

DocMeta.setdocmeta!(CmdStan, :DocTestSetup, :(using CmdStan); recursive = true)

makedocs(;
    sitename = "CmdStan.jl",
    modules = [CmdStan],
    authors = "Rob J Goedman and contributors",
    format = Documenter.HTML(;
        prettyurls = get(ENV, "CI", "false") == "true",
        canonical = "https://stanjulia.github.io/CmdStan.jl/stable/",
        edit_link = "main",
        size_threshold_ignore = ["api.md"],
    ),
    pages = [
        "Home" => "index.md",
        "Models and runs" => "model.md",
        "Methods" => [
            "Sample" => "methods/sample.md",
            "Optimize" => "methods/optimize.md",
            "Laplace" => "methods/laplace.md",
            "Pathfinder" => "methods/pathfinder.md",
            "Variational" => "methods/variational.md",
            "GenerateQuantities" => "methods/generate_quantities.md",
            "LogProb" => "methods/log_prob.md",
            "Diagnose" => "methods/diagnose.md",
        ],
        "Reading results" => "results.md",
        "Method chaining and quap" => "chaining.md",
        "Migrating from Stan.jl v10" => "migration.md",
        "API reference" => "api.md",
    ],
    checkdocs = :exports,
    warnonly = false,
)

deploydocs(; repo = "github.com/StanJulia/CmdStan.jl.git", devbranch = "main",
           push_preview = false)
