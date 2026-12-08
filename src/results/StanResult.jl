"""
    StanResult

What one `stan(model, method)` call produced: the commands, return codes and
the files CmdStan wrote. Each run has its own `run_id`, so later runs never
overwrite the files of an earlier result.

Reading those files into Julia tables (DataFrame, NamedTuple, KeyedArray,
InferenceData, MCMCChains, ...) is plan phase 3. It builds on StanIO.jl and
the existing package extensions.

Fields: `model`, `method`, `run_id`, `chains` (`:cmdstan` or `:processes`),
`cmds`, `returncodes` (one per process; `-signal` when killed),
`output_files`, `log_files`, `data_file`, `init_files`, `diagnostic_files`,
`profile_files`, `cancelled`.
"""
struct StanResult{M<:StanMethod}
    model::StanModel
    method::M
    run_id::Int
    chains::Symbol
    cmds::Vector{Cmd}
    returncodes::Vector{Int}
    output_files::Vector{String}
    log_files::Vector{String}
    data_file::Union{Nothing,String}
    init_files::Vector{String}
    diagnostic_files::Vector{String}
    profile_files::Vector{String}
    cancelled::Bool
    cache::Base.RefValue{Any}      # parsed output files, see stan_csvs
end

StanResult(args...) = StanResult(args..., Ref{Any}(nothing))

Base.success(r::StanResult) = !r.cancelled && all(==(0), r.returncodes)
method_name(r::StanResult) = method_name(r.method)

function Base.show(io::IO, r::StanResult)
    status = r.cancelled ? "cancelled" : success(r) ? "ok" : "failed"
    print(io, "StanResult(", method_name(r), ", model=\"", r.model.name,
          "\", run=", r.run_id, ", ", status, ", files=", length(r.output_files), ")")
end

"""
    StanRunError

Thrown by [`stan`](@ref) when CmdStan fails or the run is cancelled. `result`
holds the failed [`StanResult`](@ref). The message ends with the last lines of
CmdStan's output for each failed process.
"""
struct StanRunError <: Exception
    result::StanResult
    message::String
end

function Base.showerror(io::IO, e::StanRunError)
    r = e.result
    print(io, "StanRunError: method=", method_name(r), " on model `", r.model.name,
          "` (run ", r.run_id, ") ", e.message)
end

function run_error(r::StanResult; nlines = 20)
    r.cancelled && return StanRunError(r, "was cancelled")
    parts = String[]
    for (i, rc) in enumerate(r.returncodes)
        rc == 0 && continue
        log = r.log_files[i]
        lines = isfile(log) ? readlines(log) : String[]
        tail = join(lines[max(1, end - nlines + 1):end], "\n    ")
        who = length(r.returncodes) > 1 ? "process $i" : "CmdStan"
        push!(parts, "$who returned $rc. Last lines of $log:\n    $tail")
    end
    StanRunError(r, "failed.\n" * join(parts, "\n"))
end
