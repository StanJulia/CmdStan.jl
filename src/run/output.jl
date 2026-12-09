"""
    OutputSettings(; kwargs...)

CmdStan's `output` arguments, which are the same for every method.
`file`/`diagnostic_file`/`profile_file` paths are filled in by [`stan`](@ref).

`sig_figs` defaults to 18, full double precision, rather than CmdStan's 8:
results are read back by later runs (`GenerateQuantities`, `LogProb`,
`Laplace` on a mode, `init`), and Stan's constraint checks (simplex sums,
unit-vector rows of Cholesky factors, to about 1e-8) can fail on rounded
values. The CSV files are about 1.5 times larger. `sig_figs = nothing` leaves
the choice to CmdStan.
"""
Base.@kwdef struct OutputSettings
    refresh::Union{Nothing,Int} = nothing
    sig_figs::Union{Nothing,Int} = 18
    save_cmdstan_config::Union{Nothing,Bool} = nothing
    diagnostic_file::Bool = false
    profile_file::Bool = false
end
