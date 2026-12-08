"""
    OutputSettings(; kwargs...)

CmdStan's `output` arguments, which are the same for every method.
`file`/`diagnostic_file`/`profile_file` paths are filled in by [`stan`](@ref).
"""
Base.@kwdef struct OutputSettings
    refresh::Union{Nothing,Int} = nothing
    sig_figs::Union{Nothing,Int} = nothing
    save_cmdstan_config::Union{Nothing,Bool} = nothing
    diagnostic_file::Bool = false
    profile_file::Bool = false
end
