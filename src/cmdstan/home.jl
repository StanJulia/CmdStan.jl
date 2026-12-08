const _CMDSTAN_HOME = Ref{String}("")

"""
    cmdstan_home() -> String

Directory of the CmdStan installation. Taken from, in order:
`set_cmdstan_home!`, `ENV["CMDSTAN"]`, `ENV["JULIA_CMDSTAN_HOME"]`,
`ENV["CMDSTAN_HOME"]`. Throws if none is set.
"""
function cmdstan_home()
    isempty(_CMDSTAN_HOME[]) || return _CMDSTAN_HOME[]
    for key in ("CMDSTAN", "JULIA_CMDSTAN_HOME", "CMDSTAN_HOME")
        haskey(ENV, key) && return ENV[key]
    end
    error("CmdStan location unknown: set ENV[\"CMDSTAN\"] or call set_cmdstan_home!(path).")
end

"""
    set_cmdstan_home!(path)

Override the CmdStan location for this Julia session.
"""
set_cmdstan_home!(path::AbstractString) = (_CMDSTAN_HOME[] = String(path))

"""
    MIN_CMDSTAN

The oldest CmdStan that CmdstanJ supports (and is tested with): 2.40.

Older versions lack features CmdstanJ relies on, e.g. per-chain file lists for
`generate_quantities` (2.37), rank-normalized ESS and R̂ in `stansummary`
(2.36) and correct unconstrained `log_prob` input (2.39).
"""
const MIN_CMDSTAN = v"2.40.0"

"""
    cmdstan_version(home = cmdstan_home()) -> Union{VersionNumber, Nothing}

CmdStan version, read from its makefile (`nothing` if it can't be found).
"""
function cmdstan_version(home::AbstractString = cmdstan_home())
    mk = joinpath(home, "makefile")
    isfile(mk) || return nothing
    for line in eachline(mk)
        m = match(r"^CMDSTAN_VERSION\s*:=\s*([0-9.]+)", line)
        m === nothing || return VersionNumber(m[1])
    end
    nothing
end

"""
    check_cmdstan_version(home = cmdstan_home(), need = MIN_CMDSTAN)

Throw an `ErrorException` if the CmdStan at `home` is older than `need`.
"""
function check_cmdstan_version(home::AbstractString = cmdstan_home(), need::VersionNumber = MIN_CMDSTAN)
    v = cmdstan_version(home)
    v === nothing || v >= need || error(
        "CmdstanJ needs CmdStan ≥ $need, but $home is CmdStan $v. Install a newer " *
        "release (https://github.com/stan-dev/cmdstan/releases) and point to it with " *
        "ENV[\"CMDSTAN\"] or set_cmdstan_home!(path).")
    nothing
end

make_command() = Sys.iswindows() ? "mingw32-make" : "make"
