# PosteriorDB regression set: real Stan models through every CmdStan method.
#
#   julia --project=test/posteriordb test/posteriordb/runtests.jl
#
# POSTERIORDB_SET picks the posteriors: "small" (the default, the CI set),
# "full" (every posterior with reference draws, 61 in all), or a comma-separated
# list of posterior names. CmdStan comes from CMDSTAN, as for the main tests.
#
# The checks, per posterior:
# * Sample: every draw read back at the right place (each CSV column against
#   `stan_variables`), variables with the declared number of dimensions, the
#   readers agreeing with `stansummary`, and, where PosteriorDB has reference
#   draws, posterior means within 5 combined MCSEs of the reference.
# * Optimize, Laplace (on the mode), Variational, Pathfinder: runs, with every
#   value read back at the right place and the declared dimensions.
# * GenerateQuantities and LogProb on the fit: parameters copied exactly; log
#   density equal to Sample's lp__ up to a constant. (With CmdStan's default
#   of 8 significant digits instead of CmdStan.jl's 18, rounded draws fail
#   Stan's constraint checks here: dogs_nonhierarchical, normal_mixture_k.)
# * Diagnose: runs.
# Nothing is stored besides PosteriorDB itself: a CmdStan release needs no
# new expected values.

using CmdStan, PosteriorDB, Statistics, Test
using Printf: @printf, @sprintf

has_reference(pdb, name) =
    (try PosteriorDB.reference_posterior(PosteriorDB.posterior(pdb, name)) catch; nothing end) !== nothing

include("posteriors.jl")

const PDB = PosteriorDB.database()

function selected()
    s = get(ENV, "POSTERIORDB_SET", "small")
    s == "small" ? SMALL : s == "full" ? full_set(PDB) : String.(strip.(split(s, ',')))
end

# --- checks -------------------------------------------------------------------

# Variable name and indices of a CmdStan CSV column: "b.2.3" -> ("b", (2, 3)).
# (Complex "z.real" and tuple "t:1" columns do not occur in PosteriorDB.)
function split_column(c)
    m = match(r"^([A-Za-z][A-Za-z0-9_]*)((?:\.[0-9]+)*)$", c)
    m === nothing && return nothing
    m[1], Tuple(parse.(Int, split(m[2], '.'; keepempty = false)))
end

# stansummary's and PosteriorDB's "b[2,3]" as a CSV column name "b.2.3".
csv_name(k) = replace(k, "[" => ".", "," => ".", "]" => "")

# Declared number of dimensions of every variable of the model.
function declared_dims(m)
    info = model_info(m)
    d = Dict{String,Int}()
    for block in ("parameters", "transformed parameters", "generated quantities"),
            (k, v) in get(info, block, Dict())
        d[k] = v["dimensions"]
    end
    d
end

# Every CSV value is where `stan_variables` puts it, and each variable has its
# declared dimensions (plus the draws axis when the result has draws).
function check_reading(r, dims)
    d = draws(r)
    vars = stan_variables(r)
    ndraw = size(d, 1) * size(d, 3)
    with_draws = !(r.method isa Optimize)
    for (name, n) in dims
        haskey(vars, Symbol(name)) || (@test "$name read" == "missing"; continue)
        v = vars[Symbol(name)]
        @test ndims(v) == n + with_draws
        with_draws && @test size(v, 1) == ndraw
    end
    placed = 0
    for (j, c) in enumerate(column_names(r))
        endswith(c, "__") && continue
        s = split_column(c)
        s === nothing && (@test "$c" == "a column name the check can read"; continue)
        name, idx = s
        placed += 1
        v = vars[Symbol(name)]
        if with_draws
            v[:, idx...] == vec(d[:, j, :]) || (@test "$c in place" == "wrong"; return)
        else
            v[idx...] == d[end, j, 1] || (@test "$c in place" == "wrong"; return)
        end
    end
    @test placed == count(c -> !endswith(c, "__"), column_names(r)) > 0
end

function check_reference(pdb, name, fit)
    ref = PosteriorDB.load(PosteriorDB.reference_posterior(PosteriorDB.posterior(pdb, name)))
    s = stan_summary(fit)
    cols = column_names(fit)
    d = draws(fit)
    worst = 0.0
    for k in keys(ref[1])
        x = reduce(vcat, [Float64.(c[k]) for c in ref])
        i = findfirst(==(k), s.name)
        j = findfirst(==(csv_name(k)), cols)
        (i === nothing || j === nothing) && (@test "$k in fit" == "missing"; continue)
        m = mean(vec(d[:, j, :]))
        z = abs(m - mean(x)) / sqrt(s.MCSE[i]^2 + var(x) / length(x))
        worst = max(worst, z)
        z < 5 || @test "$k: mean $m vs reference $(mean(x)), z = $(round(z; digits = 1))" == "z < 5"
    end
    @test worst < 5
    worst
end

# The column table of stansummary agrees with the draws as read. stansummary
# (CmdStan 2.40) gives NaN for a column with a subnormal draw (below about
# 2.2e-308); those columns are left out, and their number returned.
function check_summary(fit)
    s = stan_summary(fit; sig_figs = 9)
    cols = column_names(fit)
    d = draws(fit)
    bad = String[]
    subnormal = 0
    for (i, n) in enumerate(s.name)
        j = findfirst(==(csv_name(n)), cols)
        j === nothing && (push!(bad, n); continue)
        x = vec(d[:, j, :])
        any(issubnormal, x) && (subnormal += 1; continue)
        m = mean(x)
        isapprox(s.Mean[i], m; rtol = 1e-6, atol = 1e-8 * (1 + abs(m))) || push!(bad, n)
    end
    @test isempty(bad)
    subnormal
end

timed(f) = (t = time(); r = f(); (r, time() - t))

function check_posterior(name; seed = 1)
    p = PosteriorDB.posterior(PDB, name)
    impl = PosteriorDB.implementation(PosteriorDB.model(p), "stan")
    data = PosteriorDB.load(PosteriorDB.dataset(p))
    skip = Dict(get(SKIP, name, Pair{Symbol,String}[]))
    times = Dict{Symbol,Float64}()
    notes = String[]
    model_name = replace(PosteriorDB.name(PosteriorDB.model(p)), r"[^A-Za-z0-9_]" => "_")
    m, times[:compile] = timed(() -> StanModel(model_name, read(PosteriorDB.path(impl), String)))
    dims = declared_dims(m)
    run(meth) = stan(m, meth; data, seed)

    fit, times[:sample] = timed(() -> run(Sample()))
    @testset "sample" begin
        @test success(fit)
        check_reading(fit, dims)
        n = check_summary(fit)
        n > 0 && push!(notes, "stansummary NaN on $n columns with subnormal draws")
        dg = sampler_diagnostics(fit)
        if !dg.ok
            flags = String[]
            sum(dg.divergent) > 0 && push!(flags, "$(sum(dg.divergent)) divergent")
            sum(dg.treedepth_hits) > 0 && push!(flags, "$(sum(dg.treedepth_hits)) at max tree depth")
            any(<(0.3), dg.ebfmi) && push!(flags, "low E-BFMI")
            isempty(dg.high_rhat) || push!(flags, "$(length(dg.high_rhat)) high R̂")
            isempty(dg.low_ess) || push!(flags, "$(length(dg.low_ess)) low ESS")
            push!(notes, "sampler: " * join(flags, ", "))
        end
        if has_reference(PDB, name)
            z = check_reference(PDB, name, fit)
            push!(notes, @sprintf("max z vs reference %.1f", z))
        end
    end
    haskey(skip, :laplace) && push!(notes, "laplace skipped: $(skip[:laplace])")
    # With the Jacobian: the mode on the unconstrained scale, which exists for
    # hierarchical models (without it the mode can sit at a scale of 0) and is
    # the mode CmdStan's docs advise for Laplace.
    for (sym, meth) in ((:optimize, Optimize(jacobian = true)), (:variational, Variational()),
                        (:pathfinder, Pathfinder()))
        haskey(skip, sym) && (push!(notes, "$sym skipped: $(skip[sym])"); continue)
        r, times[sym] = timed(() -> run(meth))
        @testset "$sym" begin
            @test success(r)
            success(r) && check_reading(r, dims)
        end
        if sym === :optimize && success(r) && !haskey(skip, :laplace)
            l, times[:laplace] = timed(() -> run(Laplace(mode = r, draws = 200)))
            @testset "laplace" begin
                @test success(l)
                success(l) && check_reading(l, dims)
            end
        end
    end
    # Diagnose: CmdStan exits with 1 when an absolute gradient error is above
    # its threshold (1e-6), which large gradients reach by rounding alone, so
    # the check is on the table: errors small relative to the gradient.
    if haskey(skip, :diagnose)
        push!(notes, "diagnose skipped: $(skip[:diagnose])")
    else
    dr, times[:diagnose] = timed(() -> stan(m, Diagnose(); data, seed, throw_on_error = false))
    @testset "diagnose" begin
        t = read_diagnose(dr.output_files[1]).gradients
        # one row per unconstrained parameter: 0, 1, …
        @test !isempty(t.param_idx) && t.param_idx == 0:length(t.param_idx)-1
        @test all(abs.(t.error) .<= 1e-4 .* max.(1, abs.(t.model)))
    end
    end

    if isempty(get(model_info(m), "generated quantities", Dict()))
        push!(notes, "no generated quantities")
    else
        g, times[:generate_quantities] = timed(() -> run(GenerateQuantities(fitted_params = fit)))
        @testset "generate_quantities" begin
            @test success(g)
            pars = keys(model_info(m)["parameters"])
            @test all(k -> stan_variable(g, Symbol(k)) == stan_variable(fit, Symbol(k)), pars)
            check_reading(g, dims)
        end
    end
    lp, times[:log_prob] = timed(() -> table(run(LogProb(constrained_params = fit))))
    @testset "log_prob" begin
        lp__ = vec(draws(fit)[:, findfirst(==("lp__"), column_names(fit)), :])
        @test length(lp.lp__) == length(lp__)
        δ = lp.lp__ .- lp__
        @test maximum(δ) - minimum(δ) < 2e-5 * (1 + maximum(abs, lp__))
    end
    times, notes
end

# --- run ----------------------------------------------------------------------

const REPORT = Tuple{String,Dict{Symbol,Float64},Vector{String}}[]

function report()
println("\nposterior", " "^42, "compile  sample  others  notes")
for (name, t, notes) in REPORT
    others = sum(v for (k, v) in t if !(k in (:compile, :sample)); init = 0.0)
    @printf("%-50s %7.1f %7.1f %7.1f  %s\n", name, t[:compile], t[:sample], others, join(notes, "; "))
end
end

try
    @testset "PosteriorDB regression set" begin
        for name in selected()
            @testset "$name" begin
                times, notes = check_posterior(name)
                push!(REPORT, (name, times, notes))
            end
        end
    end
finally
    report()
end
