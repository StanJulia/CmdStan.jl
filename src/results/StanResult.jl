"""
    StanResult

What one `stan(model, method)` call produced: the command, return code and the
files CmdStan wrote. Reading those files into Julia tables (DataFrame,
NamedTuple, KeyedArray, InferenceData, MCMCChains, ...) is plan phase 3. It
builds on StanIO.jl and the existing package extensions.
"""
struct StanResult{M<:StanMethod}
    model::StanModel
    method::M
    cmd::Cmd
    returncode::Int
    output_files::Vector{String}
    log_file::String
    diagnostic_file::Union{Nothing,String}
    profile_file::Union{Nothing,String}
end

Base.success(r::StanResult) = r.returncode == 0
method_name(r::StanResult) = method_name(r.method)

function Base.show(io::IO, r::StanResult)
    print(io, "StanResult(", method_name(r), ", model=\"", r.model.name,
          "\", rc=", r.returncode, ", files=", length(r.output_files), ")")
end
