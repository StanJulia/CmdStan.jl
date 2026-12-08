module MCMCChainsExt

using CmdstanJ
using CmdstanJ: StanResult, is_method_column
import MCMCChains

"""
    MCMCChains.Chains(r::StanResult; warmup = false)

The draws as an `MCMCChains.Chains`, with CmdStan's `__` columns in the
`:internals` section and the rest in `:parameters`. Names are the CSV column
names (`"b.1"`, …). Complex columns stay as separate `.real`/`.imag` columns.
"""
function MCMCChains.Chains(r::StanResult; warmup::Bool = false)
    names = column_names(r)
    internals = filter(is_method_column, names)
    params = filter(!is_method_column, names)
    MCMCChains.Chains(draws(r; warmup), names,
        Dict(:parameters => params, :internals => internals))
end

end
