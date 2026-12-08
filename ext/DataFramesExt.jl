module DataFramesExt

using CmdstanJ
using CmdstanJ: StanResult, Diagnose, stan_csvs
import DataFrames

"""
    DataFrame(r::StanResult; warmup = false, nested = false)

* `nested = false`: one row per draw, columns `chain`, `draw`, then every CSV
  column (`"b.1"`, `"b.2"`, …), as `table(r)` gives (v10's `:dataframe`).
* `nested = true`: one column per variable; each cell holds that draw's
  value, shaped as declared (a `Vector`, `Matrix`, complex number or `Tuple`)
  (v10's `:nesteddataframe`).

For `Diagnose`, the gradient comparison table. For a `DataFrame` per chain,
use `groupby(DataFrame(r), :chain)`.
"""
function DataFrames.DataFrame(r::StanResult; warmup::Bool = false, nested::Bool = false)
    (nested && !(r.method isa Diagnose)) || return DataFrames.DataFrame(CmdstanJ.table(r; warmup))
    nt = CmdstanJ.all_variables(r; warmup)
    nrows = size(first(nt), 1)
    nch = length(stan_csvs(r))
    n = nrows ÷ nch
    df = DataFrames.DataFrame(chain = repeat(1:nch; inner = n), draw = repeat(1:n; outer = nch))
    for (name, x) in pairs(nt)
        df[!, name] = ndims(x) == 1 ? x :
            [copy(selectdim(x, 1, i)) for i in 1:nrows]
    end
    df
end

end
