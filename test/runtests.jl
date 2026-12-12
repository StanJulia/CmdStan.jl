using CmdStan, Test, Tables
using DataFrames, MCMCChains, InferenceObjects

const S = CmdStan
args(m) = S.method_args(m)

# Pkg.test shows nothing until the summary at the end, so each group of tests
# prints a line as it starts, with the time since the start. For every model
# build and CmdStan run, set JULIA_DEBUG=CmdStan.
const test_start = time()
println("[  0s] compiling the tests")
macro group(name, body)
    esc(quote
        println("[", lpad(round(Int, time() - test_start), 3), "s] ", $name)
        flush(stdout)
        @testset $name $body
    end)
end

@testset "CmdStan.jl" begin

@group "method arguments (no CmdStan needed)" begin
    @test args(Sample()) == String[]
    @test args(Sample(num_samples = 500, delta = 0.9)) ==
        ["num_samples=500", "adapt", "delta=0.9"]
    @test args(Sample(engine = :static, int_time = 3.0)) ==
        ["algorithm=hmc", "engine=static", "int_time=3.0"]
    @test args(Sample(algorithm = :fixed_param)) == ["algorithm=fixed_param"]
    # max_depth / int_time imply the engine, and follow `engine=` directly
    @test args(Sample(max_depth = 12, metric = :dense_e)) ==
        ["algorithm=hmc", "engine=nuts", "max_depth=12", "metric=dense_e"]
    @test args(Sample(int_time = 1.0)) == ["algorithm=hmc", "engine=static", "int_time=1.0"]
    @test_throws ArgumentError args(Sample(engine = :static, max_depth = 5))
    @test_throws ArgumentError args(Sample(algorithm = :fixed_param, stepsize = 0.1))

    @test args(Optimize(jacobian = true)) == ["jacobian=1"]
    @test args(Optimize(history_size = 7)) == ["algorithm=lbfgs", "history_size=7"]
    @test_throws ArgumentError args(Optimize(algorithm = :newton, tol_obj = 1e-8))

    @test args(Variational(algorithm = :fullrank, adapt_iter = 20)) ==
        ["algorithm=fullrank", "adapt", "iter=20"]
    @test args(Pathfinder(num_paths = 4, psis_resample = false)) ==
        ["num_paths=4", "psis_resample=0"]
    @test args(Laplace(mode = "opt.csv", draws = 100)) == ["mode=opt.csv", "draws=100"]
    @test args(GenerateQuantities(fitted_params = "fit.csv")) == ["fitted_params=fit.csv"]
    @test_throws ArgumentError args(LogProb())
    @test args(Diagnose(epsilon = 1e-6)) == ["test=gradient", "epsilon=1.0e-6"]
end

@group "cmdline (no CmdStan needed)" begin
    m = StanModel("dummy", "parameters { real x; } model { x ~ normal(0, 1); }";
                  compile = false)
    c = cmdline(m, Sample(num_samples = 10); num_chains = 4, seed = 1,
                data_file = "d.json", output_file = "o.csv",
                output = OutputSettings(sig_figs = 18))
    @test c.exec == [m.exec_path, "method=sample", "num_samples=10", "num_chains=4",
        "id=1", "data", "file=d.json", "random", "seed=1", "output", "file=o.csv",
        "sig_figs=18"]
    @test_throws ArgumentError cmdline(m, Optimize(); num_chains = 4)
end

@group "model options and data checks (no CmdStan needed)" begin
    m = StanModel("dummy", "parameters { real x; } model { x ~ normal(0, 1); }";
                  compile = false, stanc_options = ["--O1"],
                  cpp_options = Dict(:STAN_THREADS => true), include_paths = ["inc"])
    @test m.cpp_options == Dict("STAN_THREADS" => "true")
    @test S.stanc_flags(m) == ["--O1", "--include-paths=" * abspath("inc")]
    @test_throws ArgumentError StanModel("empty", "  ")
    @test_throws ArgumentError StanModel("not_a_stan_file.txt")
    @test_throws ArgumentError StanModel("/no/such/file.stan")

    @test S.value_dims(3) == 0
    @test S.value_dims([1, 2]) == 1
    @test S.value_dims(zeros(2, 3)) == 2
    @test S.value_dims([[1.0, 2.0], [3.0, 4.0]]) == 2
    @test S.value_dims(Int[]) === nothing
    @test S.all_ints([1, 2]) && !S.all_ints([1.0, 2.0]) && !S.all_ints(true)

    # Fake `stanc --info` so the check runs without CmdStan.
    m.info = Dict{String,Any}("inputs" => Dict{String,Any}(
        "N" => Dict("type" => "int", "dimensions" => 0),
        "y" => Dict("type" => "int", "dimensions" => 1),
        "X" => Dict("type" => "real", "dimensions" => 2)))
    @test check_data(m, (N = 2, y = [0, 1], X = zeros(2, 2), extra = "ok")) === nothing
    @test check_data(m, Dict("N" => 0, "y" => Int[], "X" => [[1.0, 2.0]])) === nothing
    err = try check_data(m, (N = 2.0, y = [[0], [1]])); "" catch e; sprint(showerror, e) end
    @test occursin("`X` is missing", err)
    @test occursin("`N` is declared int", err)
    @test occursin("`y` has 2 dimension(s), the program declares 1", err)
    @test_throws ArgumentError check_data(m, nothing)

    @test S.min_cmdstan_version(Laplace(mode = "opt.csv")) == S.MIN_CMDSTAN == v"2.40.0"
    @test S.min_cmdstan_version(Pathfinder()) == S.min_cmdstan_version(Sample()) == v"2.40.0"
    # An older CmdStan is refused with a clear message
    old = mktempdir()
    write(joinpath(old, "makefile"), "CMDSTAN_VERSION := 2.36.0\n")
    @test cmdstan_version(old) == v"2.36.0"
    err = try S.check_cmdstan_version(old); nothing catch e; e end
    @test err isa ErrorException && occursin("needs CmdStan ≥ 2.40.0", err.msg) &&
          occursin("2.36.0", err.msg)
    write(joinpath(old, "makefile"), "CMDSTAN_VERSION := 2.40.1\n")
    @test S.check_cmdstan_version(old) === nothing
    @test S.check_cmdstan_version(mktempdir()) === nothing     # version unknown: let it try
end

@group "run numbers (no CmdStan needed)" begin
    d = mktempdir()
    src = "parameters { real x; } model { x ~ normal(0, 1); }"
    m = StanModel("rn", src; tmpdir = d, compile = false)
    # Files of earlier runs, as left by an earlier session; run 5 has no log.
    for f in ("rn_sample_run3.log", "rn_sample_run5_1.csv", "rn_sample_run12_config.json",
              "rn_optimize_run40.csv", "rn2_sample_run99.log", "rn_sample_runner.txt")
        touch(joinpath(d, f))
    end
    @test S.highest_run(d, "rn_sample_run") == 12
    @test S.highest_run(d, "rn_pathfinder_run") == 0
    @test first(S.reserve_run(m, "sample")) == 13
    @test isfile(joinpath(d, "rn_sample_run13.log"))
    @test first(S.reserve_run(m, "sample")) == 14
    @test first(S.reserve_run(m, "optimize")) == 41
    # A second StanModel with the same name and folder (a notebook cell run
    # again) continues the numbering instead of reusing it.
    m2 = StanModel("rn", src; tmpdir = d, compile = false)
    @test first(S.reserve_run(m2, "sample")) == 15
    # Deleted runs are not reused; the folder is not scanned again.
    rm(joinpath(d, "rn_sample_run14.log"))
    @test first(S.reserve_run(m, "sample")) == 16
end

@group "CSV header parsing (no CmdStan needed)" begin
    hdr = ["lp__", "theta", "b.1", "b.2", "z.real", "z.imag",
           "w.1.real", "w.1.imag", "w.2.real", "w.2.imag",
           "t:1", "t:2.1", "t:2.2", "M.1.1", "M.2.1", "M.1.2", "M.2.2",
           "at.1:1", "at.1:2", "at.2:1", "at.2:2", "n:1", "n:2:1", "n:2:2"]
    vs = parse_variables(hdr)
    @test [v.name for v in vs] == ["lp__", "theta", "b", "z", "w", "t", "M", "at", "n"]
    byname = Dict(v.name => v for v in vs)
    @test byname["b"].dims == (2,) && byname["b"].cols == 3:4
    @test byname["z"].kind == :complex && byname["z"].dims == ()
    @test byname["w"].kind == :complex && byname["w"].dims == (2,)
    @test byname["t"].kind == :tuple && length(byname["t"].elements) == 2
    @test byname["M"].dims == (2, 2)
    @test byname["at"].kind == :tuple && byname["at"].dims == (2,)

    data = Float64[0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23
                   0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23]
    @test S.extract(byname["theta"], data) == [1.0, 1.0]
    @test S.extract(byname["M"], data)[1, :, :] == [13 15; 14 16]
    @test S.extract(byname["z"], data)[1] == 4 + 5im
    @test S.extract(byname["w"], data)[1, :] == [6 + 7im, 8 + 9im]
    @test S.extract(byname["t"], data)[1] == (10.0, [11.0, 12.0])
    @test S.extract(byname["at"], data)[1, :] == [(17.0, 18.0), (19.0, 20.0)]
    @test S.extract(byname["n"], data)[2] == (21.0, (22.0, 23.0))
end

@group "Stan JSON layout (no CmdStan needed)" begin
    j = S.stan_json((M = [1 2 3; 4 5 6], z = 1 + 2im, t = (1, [1 2; 3 4]), b = true,
                     A = reshape(1:8, 2, 2, 2), v = [1.0, 2.0]))
    @test j["M"] == [[1, 2, 3], [4, 5, 6]]           # rows, not columns
    @test j["z"] == [1, 2] && j["b"] === 1 && j["v"] == [1.0, 2.0]
    @test j["t"] == Dict("1" => 1, "2" => [[1, 2], [3, 4]])
    @test j["A"][1][2] == [3, 7]                       # A[1, 2, :]
    @test_throws ArgumentError S.method_args(Laplace(mode = (theta = 0.5,)))
end

@group "Windows: PATH for CmdStan programs (no CmdStan needed)" begin
    c = `prog help-all`
    @test S.cmdstan_cmd(c, "/cmdstan"; windows = false) === c
    w = S.cmdstan_cmd(c, "/cmdstan"; windows = true, gxx = "/mingw64/bin/g++.exe",
                      bindir = "/julia/bin", path = "/julia/bin;/x;/mingw64/bin;/y")
    path = only(filter(startswith("PATH="), w.env))
    tbb = joinpath("/cmdstan", "stan", "lib", "stan_math", "lib", "tbb")
    # MinGW first, then TBB; Julia's bin left out; nothing twice
    @test path == "PATH=" * join(["/mingw64/bin", tbb, "/x", "/y"], ';')
    @test w.exec == c.exec
    w2 = S.cmdstan_cmd(c, "/cmdstan"; windows = true, gxx = nothing,
                       bindir = "/julia/bin", path = "/julia/bin/;/x")
    @test only(filter(startswith("PATH="), w2.env)) == "PATH=" * join([tbb, "/x"], ';')
end

@group "help-all parsing (no CmdStan needed)" begin
    text = """
      method=<list element>
        Analysis method
        Valid values: sample, optimize
        Defaults to sample

        sample
          Bayesian inference
          Valid subarguments: num_samples, adapt

          num_samples=<int>
            Number of sampling iterations
            Valid values: 0 < num_samples
            Defaults to 1000

          adapt
            Warmup Adaptation

            delta=<double>
              Adaptation target acceptance statistic
              Valid values: 0.100000 <= delta <= 1.000000
              Defaults to 0.8

      id=<int>
        Unique process identifier
        Valid values: id >= 0
        Defaults to 1
    """
    t = S.parse_help_all(text)
    @test [a.path for a in t] == ["method", "method.sample.num_samples",
                                  "method.sample.adapt.delta", "id"]
    @test t[3].type == "double" && t[3].default == "0.8"
    @test S.valid_check(t[1])(:optimize) && !S.valid_check(t[1])(:adam)
    @test S.valid_check(t[4])(0) && !S.valid_check(t[4])(-1)
    # num_samples and delta use the corrected rules (VALID_OVERRIDES).
    @test S.valid_check(t[2])(0) && !S.valid_check(t[2])(-1)
    @test S.valid_check(t[3])(0.1) && S.valid_check(t[3])(0.99) && !S.valid_check(t[3])(1.0)
    @test S.argument_fields(Sample, t) ==
        Dict("method.sample.num_samples" => :num_samples, "method.sample.adapt.delta" => :delta)
end

home = try cmdstan_home() catch; "" end
if isempty(home) || !isdir(home)
    # On CI a missing CmdStan is a setup error, not a reason to skip.
    get(ENV, "CI", "false") == "true" && error("CmdStan not found on CI (set ENV[\"CMDSTAN\"])")
    @info "CmdStan not found: skipping end-to-end tests"
else
@group "CmdStan's argument tree (help-all) and the method structs" begin
    m = StanModel("argtree", "parameters { real a; } model { a ~ normal(0, 1); }")
    tree = cmdstan_arguments(m)
    @test length(tree) > 80 && all(a -> !isempty(a.type), tree)

    # Coverage: every CmdStan argument of a method is a field, and every field
    # an argument, apart from these. A new CmdStan release that adds, renames
    # or removes an argument fails here, naming it.
    not_fields = Dict(Sample => ["method.sample.num_chains"],                # a stan keyword
                      GenerateQuantities => ["method.generate_quantities.num_chains"],
                      Diagnose => ["method.diagnose.test"])                  # only "gradient"
    for T in (Sample, Optimize, Variational, Pathfinder, Laplace,
              GenerateQuantities, LogProb, Diagnose)
        fmap = S.argument_fields(T, tree)
        args = [a.path for a in S.method_arguments(T, tree)]
        @test sort(setdiff(args, keys(fmap))) == sort(get(not_fields, T, String[]))
        @test isempty(setdiff(fieldnames(T), values(fmap)))
    end

    # The rules match what CmdStan accepts: each bound's end point is tried on
    # the executable (VALID_OVERRIDES corrects help-all where it is wrong).
    lists = Set(a.path for a in tree if a.type == "list element")
    function tokens(path, value)
        parts = split(path, '.'); out = String[]
        for i in 1:length(parts)-1
            p = join(parts[1:i], '.')
            p in lists && continue
            push!(out, i > 1 && join(parts[1:i-1], '.') in lists ?
                       "$(parts[i-1])=$(parts[i])" : String(parts[i]))
        end
        push!(out, "$(parts[end])=$value")
    end
    function accepts(path, value)
        out = IOBuffer()
        # Through cmdstan_cmd, as CmdStan.jl starts every CmdStan program: on
        # Windows the model needs MinGW's DLLs, not those in Julia's bin folder.
        cmd = S.cmdstan_cmd(`$(m.exec_path) $(tokens(path, value)) output file=$(joinpath(m.tmpdir, "probe.csv"))`,
                            m.cmdstan_home)
        run(pipeline(ignorestatus(cmd); stdout = out, stderr = out))
        !occursin("is not a valid value", String(take!(out)))
    end
    nprobed = 0
    for a in tree
        startswith(a.path, "method.") || continue
        rule = S.valid_text(a)
        for m2 in eachmatch(r"(-?[0-9.]+) (<=?) [a-z_]+|[a-z_]+ (<=?) (-?[0-9.]+)", rule)
            v, op = m2[1] !== nothing ? (m2[1], m2[2]) : (m2[4], m2[3])
            v = a.type == "double" ? v : string(round(Int, parse(Float64, v)))
            ok = accepts(a.path, v)
            ok == (op == "<=") || @warn "CmdStan disagrees with the rule" a.path rule v ok
            @test ok == (op == "<=")
            nprobed += 1
        end
    end
    @test nprobed > 30

    # Out-of-range values and unknown choices fail before CmdStan runs.
    for bad in (Sample(delta = 1.0), Sample(num_samples = -1), Sample(metric = :dense),
                Optimize(algorithm = :adam), Variational(eta = 0.0), Pathfinder(num_paths = 0))
        @test_throws ArgumentError stan(m, bad; num_chains = 1)
    end
    err = try stan(m, Sample(delta = 1.5)); "" catch e; sprint(showerror, e) end
    @test occursin("delta = 1.5", err) && occursin("0.1 <= delta < 1", err)
    @test success(stan(m, Sample(num_samples = 0, num_warmup = 10); num_chains = 1))

    # The defaults in the method pages are CmdStan's.
    pages = (Sample => "sample", Optimize => "optimize", Laplace => "laplace",
             Pathfinder => "pathfinder", Variational => "variational",
             GenerateQuantities => "generate_quantities", LogProb => "log_prob",
             Diagnose => "diagnose")
    docdir = joinpath(@__DIR__, "..", "docs", "src", "methods")
    norm(s) = (s = strip(replace(s, "`" => "", "2π" => string(2π))); startswith(s, ":") ? s[2:end] :
               s in ("none", "(required)", "—") ? "" : s)
    same(d, c) = (x = tryparse(Float64, d); y = tryparse(Float64, c);
                  x !== nothing && y !== nothing ? isapprox(x, y; rtol = 1e-4) : d == c)
    ncompared = 0
    for (T, p) in pages
        fmap = S.argument_fields(T, tree)
        for line in eachline(joinpath(docdir, p * ".md"))
            row = match(r"^\| ((?:`[a-z_0-9]+`(?:, )?)+) \| ([^|]*) \|", line)
            row === nothing && continue
            fs = Symbol.(getindex.(eachmatch(r"`([a-z_0-9]+)`", row[1]), 1))
            ds = norm.(split(row[2], ", "))
            length(ds) == length(fs) || (ds = fill(norm(row[2]), length(fs)))
            for (f, d) in zip(fs, ds)
                paths = [k for (k, v) in fmap if v == f]
                isempty(paths) && continue
                c = tree[findfirst(a -> a.path == paths[1], tree)].default
                # "as [Optimize](optimize.md)": Optimize's CmdStan default must agree.
                if startswith(d, "as [Optimize]")
                    ofields = S.argument_fields(Optimize, tree)
                    d = tree[findfirst(a -> get(ofields, a.path, nothing) == f, tree)].default
                end
                same(d, c) || @warn "Documented default differs from CmdStan's" T f d c
                @test same(d, c)
                ncompared += 1
            end
        end
    end
    @test ncompared > 50
end

@group "end-to-end, all methods on one model (CmdStan $(cmdstan_version()))" begin
    src = """
    data { int<lower=0> N; array[N] int<lower=0,upper=1> y; }
    parameters { real<lower=0,upper=1> theta; }
    model { theta ~ beta(1, 1); y ~ bernoulli(theta); }
    generated quantities { int y_rep = bernoulli_rng(theta); }
    """
    data = (N = 10, y = [0, 1, 0, 0, 0, 0, 0, 0, 0, 1])
    m = StanModel("bernoulli", src)

    fit = stan(m, Sample(num_samples = 200); data, num_chains = 2, seed = 42)
    @test success(fit) && all(isfile, fit.output_files)

    opt = stan(m, Optimize(jacobian = true); data)
    @test success(opt)

    for meth in (Variational(), Pathfinder(), Diagnose(),
                 Laplace(mode = opt.output_files[1], draws = 100),
                 GenerateQuantities(fitted_params = fit.output_files[1]))
        r = stan(m, meth; data, seed = 1)
        @test success(r)
    end

    params = joinpath(m.tmpdir, "theta.json")
    write(params, "{\"theta\": 0.3}")
    @test success(stan(m, LogProb(constrained_params = params); data))

    # Data checked before CmdStan runs
    @test model_info(m)["parameters"]["theta"]["dimensions"] == 0
    @test_throws ArgumentError stan(m, Sample(); data = (N = 10,))
    @test_throws ArgumentError stan(m, Sample(); data = (N = 2, y = [0.0, 1.0]))
end

@group "compilation: files, includes, cache, errors" begin
    # A program that has never been built, so the first build is a cache miss.
    tag = string(rand(UInt64); base = 16)
    dir = mktempdir()
    write(joinpath(dir, "prior.stanfunctions"),
          "real my_prior_lpdf(real x) { return normal_lpdf(x | 0, 1); }\n")
    file = joinpath(dir, "inc_model.stan")
    write(file, """
    // $tag
    functions { #include prior.stanfunctions }
    parameters { real mu; }
    model { mu ~ my_prior(); }
    """)

    m1 = StanModel(file)
    @test m1.name == "inc_model" && isfile(m1.exec_path)
    @test dirname(file) in m1.include_paths
    @test any(endswith("prior.stanfunctions"), model_info(m1)["included_files"])
    @test isfile(joinpath(S.cache_dir(), S.cache_key(m1), basename(m1.exec_path)))
    @test S.built_key(m1) == S.cache_key(m1)
    @test success(stan(m1, Sample(num_samples = 50); seed = 1))

    # Same program in a new tmpdir: copied from the cache, no C++ build.
    t = @elapsed m2 = StanModel(file)
    @test m2.tmpdir != m1.tmpdir && isfile(m2.exec_path)
    @test t < 5

    # Changing an included file changes the cache key.
    k1 = S.cache_key(m1)
    write(joinpath(dir, "prior.stanfunctions"),
          "real my_prior_lpdf(real x) { return normal_lpdf(x | 0, 2); }\n")
    @test S.cache_key(m1) != k1
    m1.stanc_options = ["--O0"]
    @test S.cache_key(m1) != k1

    # Changed options in the same tmpdir: compile! rebuilds (not by file times).
    # cache = false, so the C++ build really runs.
    mo = StanModel("opts_$tag", "parameters { real x; } model { x ~ normal(0, 1); }";
                   cache = false)
    k0, t0 = S.built_key(mo), mtime(mo.exec_path)
    compile!(mo); @test mtime(mo.exec_path) == t0          # up to date: kept
    sleep(1.1)
    mo.stanc_options = ["--O1"]
    compile!(mo)
    @test S.built_key(mo) == S.cache_key(mo) != k0 && mtime(mo.exec_path) > t0
    t1 = mtime(mo.exec_path); sleep(1.1)
    compile!(mo; force = true); @test mtime(mo.exec_path) > t1   # force rebuilds

    # A relative tmpdir works (make runs in CmdStan's folder).
    cd(mktempdir()) do
        mr = StanModel("rel", "parameters { real x; } model { x ~ normal(0, 1); }";
                       tmpdir = "relative_dir", cache = false)
        @test isabspath(mr.tmpdir) && isfile(mr.exec_path)
    end

    # Spaces: CmdStan's makefile splits paths at them. A tmpdir or name with a
    # space is refused; an include folder with one (here the .stan file's own
    # folder) is reached through a symlink in tmpdir.
    sp = joinpath(mktempdir(), "with space"); mkpath(sp)
    @test_throws ArgumentError StanModel("sp", "parameters { real x; } model { }"; tmpdir = sp)
    @test_throws ArgumentError StanModel("a b", "parameters { real x; } model { }")
    write(joinpath(sp, "prior.stanfunctions"),
          "real my_prior_lpdf(real x) { return normal_lpdf(x | 0, 1); }\n")
    write(joinpath(sp, "spaced.stan"), """
    // $tag
    functions { #include prior.stanfunctions }
    parameters { real mu; }
    model { mu ~ my_prior(); }
    """)
    ms = StanModel(joinpath(sp, "spaced.stan"); cache = false)
    @test isfile(ms.exec_path) && sp in ms.include_paths
    @test islink(joinpath(ms.tmpdir, "include_1"))
    @test success(stan(ms, Sample(num_samples = 50); seed = 1))

    # stanc errors are reported without starting the C++ build.
    err = try StanModel("bad", "parameters { real x } model { }"); "" catch e; e end
    @test err isa StanModelError && occursin("Syntax error", err.message)
end

@group "running: run ids, chains, inits, logs, async, errors" begin
    m = StanModel("bern2", """
    data { int<lower=0> N; array[N] int<lower=0,upper=1> y; }
    parameters { real<lower=0,upper=1> theta; }
    model { y ~ bernoulli(theta); }
    """)
    data = (N = 4, y = [0, 1, 0, 1])
    # One draw with a tiny step and no warmup stays at the init.
    still = Sample(num_warmup = 0, num_samples = 1, adapt_engaged = false, stepsize = 1e-9)
    draw(f) = parse(Float64, split(last(filter(!startswith("#"), readlines(f))), ",")[end])

    # Unique files per run
    r1 = stan(m, still; data)
    r2 = stan(m, still; data)
    @test (r1.run_id, r2.run_id) == (1, 2)
    @test isdisjoint(r1.output_files, r2.output_files) && all(isfile, r1.output_files)

    for ch in (:cmdstan, :processes)
        r = stan(m, still; data, num_chains = 2, chains = ch,
                 init = [(theta = 0.1,), (theta = 0.9,)])
        @test r.chains == ch
        @test draw.(r.output_files) ≈ [0.1, 0.9] atol = 1e-4
        @test length(r.log_files) == (ch == :processes ? 2 : 1)
        @test all(isfile, r.log_files) && length(r.init_files) == 2
        @test length(r.returncodes) == length(r.cmds) == length(r.log_files)
    end
    # No leftover placeholder log for :processes
    rp = stan(m, still; data, num_chains = 2, chains = :processes)
    @test !isfile(joinpath(m.tmpdir, "bern2_sample_run$(rp.run_id).log"))

    @test_throws ArgumentError stan(m, still; data, num_chains = 2, init = [(theta = 0.5,)])
    @test_throws ArgumentError stan(m, still; data, chains = :threads)

    # Logging to the terminal and the log file
    out = mktemp() do path, io
        redirect_stdout(io) do
            stan(m, still; data, num_chains = 2, chains = :processes, show_logging = true)
        end
        flush(io); read(path, String)
    end
    @test occursin("chain 1: method = sample", out) && occursin("chain 2: id = 2", out)

    # Errors carry CmdStan's message; throw_on_error = false returns the result.
    err = try stan(m, still; data, init = (theta = 5.0,)); nothing catch e; e end
    @test err isa StanRunError && occursin("Initialization failed", sprint(showerror, err))
    @test !success(err.result)
    r = stan(m, still; data, init = (theta = 5.0,), throw_on_error = false)
    @test !success(r) && r.returncodes != [0]

    # Async and cancellation
    job = stan(m, Sample(num_samples = 100); data, async = true)
    @test job isa StanRun
    @test success(fetch(job))
    job = stan(m, Sample(num_samples = 10^8); data, async = true)
    sleep(0.5)
    kill(job)
    err = try fetch(job); nothing catch e; e end
    @test err isa StanRunError && err.result.cancelled
    @test istaskdone(job)
end

@group "reading results, all methods" begin
    m = StanModel("rd", """
    data { int N; array[N] int y; }
    parameters { real<lower=0,upper=1> theta; vector[2] b; }
    model { y ~ bernoulli(theta); b ~ normal(0, 1); }
    generated quantities {
      int yr = bernoulli_rng(theta);
      complex z = to_complex(theta, 2 * theta);
      tuple(real, array[2] int) t = (theta, {1, 2});
      matrix[2, 2] M = [[1, 2], [3, 4]];
    }
    """)
    data = (N = 4, y = [0, 1, 0, 1])
    s = stan(m, Sample(num_samples = 50, num_warmup = 100, save_warmup = true,
                       save_metric = true); data, num_chains = 2, seed = 1,
             output = OutputSettings(save_cmdstan_config = true))

    @test size(draws(s)) == (50, 20, 2)
    @test size(draws(s; warmup = true)) == (150, 20, 2)
    @test column_names(s)[8] == "theta"
    sv = stan_variables(s)
    @test keys(sv) == (:theta, :b, :yr, :z, :t, :M)
    @test size(sv.theta) == (100,) && size(sv.b) == (100, 2) && size(sv.M) == (100, 2, 2)
    @test sv.M[1, :, :] == [1 2; 3 4]
    @test sv.z ≈ complex.(sv.theta, 2 .* sv.theta) rtol = 1e-6   # CSV has 8 sig figs
    @test sv.t[1] == (sv.theta[1], [1, 2])
    # Declared ints are Int, also inside tuples; reals stay Float64
    @test sv.yr isa Vector{Int} && sv.M isa Array{Float64,3} && sv.theta isa Vector{Float64}
    @test sv.t isa Vector{Tuple{Float64,Vector{Int}}}
    @test stan_variable(s, :yr; warmup = true) isa Vector{Int}
    @test stan_variable(s, :theta) == sv.theta
    @test stan_variable(s, "theta"; warmup = true)[101:150] == sv.theta[1:50]
    @test_throws ArgumentError stan_variable(s, :nope)
    mv = method_variables(s)
    @test :lp__ in keys(mv) && size(mv.lp__) == (50, 2)

    md = stan_metadata(s)
    @test md.config["sample.num_warmup"] == 100 && md.config["random.seed"] == 1
    @test length(md.stepsize) == 2 && all(>(0), md.stepsize)
    @test md.num_warmup_draws == [100, 100]
    @test length(md.inv_metric[1]) == 3
    @test metric(s)[1]["stepsize"] ≈ md.stepsize[1] rtol = 1e-4
    @test cmdstan_config(s)["method"]["value"] == "sample"
    # Run 1's files are not run 10's: copies under the name of run `<id>0`
    # (which starts with this run's name) are not picked up.
    for f in vcat(S.run_files(s, "_metric", ".json"), S.run_files(s, "_config", ".json"))
        cp(f, replace(f, "_run$(s.run_id)_" => "_run$(s.run_id)0_"))
    end
    @test length(metric(s)) == 2
    @test length(S.run_files(s, "_config", ".json")) == 1

    t = table(s)
    @test keys(t)[1:3] == (:chain, :draw, :lp__) && length(t.chain) == 100
    @test t.theta == sv.theta
    @test Tables.istable(s) && Tables.columns(s).theta == sv.theta

    nt = stan_variables(s; include_internals = true)
    @test nt.theta == sv.theta && nt.treedepth__ isa Vector{Int} && nt.divergent__ isa Vector{Bool}
    ntc = stan_variables(s; by_chain = true)
    @test size(ntc.b) == (50, 2, 2) && !haskey(ntc, :lp__)
    @test ntc.b[:, 2, 1] == sv.b[51:100, 1]
    @test eltype(t.treedepth__) == Int && eltype(t.divergent__) == Bool
    @test eltype(t.yr) == Int && eltype(t[Symbol("t:2.1")]) == Int && eltype(t[Symbol("t:1")]) == Float64
    @test nt.yr isa Vector{Int} && ntc.yr isa Matrix{Int}
    @test draws(s) isa Array{Float64,3}                  # one numeric array, as in the CSV

    # Extensions
    df = DataFrame(s)
    @test size(df) == (100, 22) && df.theta == sv.theta
    nd = DataFrame(s; nested = true)
    @test names(nd)[end-5:end] == ["theta", "b", "yr", "z", "t", "M"]
    @test nd.M[1] == [1 2; 3 4] && nd.b[51] == sv.b[51, :]
    @test eltype(df.yr) == Int && eltype(nd.yr) == Int
    @test size(DataFrame(s; warmup = true), 1) == 300
    ch = Chains(s)
    @test size(ch) == (50, 20, 2)
    @test :lp__ in names(ch, :internals) && :theta in names(ch, :parameters)
    id = @test_logs (:warn, r"tuples") inferencedata(s; posterior_predictive_var = :yr)
    @test keys(id.sample_stats) == (:lp, :acceptance_rate, :step_size, :tree_depth,
                                    :n_steps, :diverging, :energy)
    @test keys(id.posterior) == (:theta, :b, :z_real, :z_imag, :M)
    @test :yr in keys(id.posterior_predictive)
    @test size(id.posterior.b) == (50, 2, 2) && size(id.warmup_posterior.theta) == (100, 2)
    @test_throws ArgumentError inferencedata(s; log_likelihood_var = :nope)

    ss = stan_summary(s)
    @test ss.name[1] == "lp__" && "theta" in ss.name && !any(startswith("z"), ss.name)
    @test :R_hat in keys(ss)
    # Quoted names with commas (matrices) stay whole, and values stay aligned
    i = findfirst(==("M[2,1]"), ss.name)
    @test i !== nothing && ss.Mean[i] == 3.0 && "M[1,2]" in ss.name

    # The same CSVs as plain files, copied elsewhere (as from an earlier session,
    # CmdStanPy or cmdstanr): the same summary, complex columns left out too.
    elsewhere = mktempdir()
    files = [cp(f, joinpath(elsewhere, "chain_$i.csv")) for (i, f) in enumerate(s.output_files)]
    sf = stan_summary(files)
    @test keys(sf) == keys(ss) && all(k -> isequal(sf[k], ss[k]), keys(ss))
    @test length(stan_summary(files[1]).name) == length(ss.name)
    @test stan_summary(files; percentiles = [10, 90]) |> keys |> k -> (Symbol("10%") in k)
    @test_throws ArgumentError stan_summary(joinpath(elsewhere, "missing.csv"))
    @test_throws ArgumentError stan_summary(String[])

    o = stan(m, Optimize(); data)
    @test_throws ArgumentError stan_summary(o.output_files)   # no draws
    @test stan_variable(o, :theta) isa Float64 && 0.3 < stan_variable(o, :theta) < 0.7
    @test stan_variable(o, :M) == [1 2; 3 4]
    @test stan_variable(o, :yr) isa Int
    ov = stan_variables(o; include_internals = true)
    @test ov.theta == stan_variable(o, :theta) && ov.lp__ isa Float64
    @test stan_variables(o; by_chain = true).theta isa Float64
    oi = stan(m, Optimize(save_iterations = true); data)
    @test size(draws(oi), 1) > 1
    @test stan_variable(oi, :theta) == draws(oi)[end, 3, 1]

    v = stan(m, Variational(output_samples = 30); data, seed = 1)
    @test size(draws(v)) == (30, 16, 1)
    @test variational_params(v).theta isa Float64
    @test variational_params(v).yr isa Float64            # a mean, may be fractional
    @test stan_variable(v, :yr) isa Vector{Int}

    p = stan(m, Pathfinder(num_draws = 20, num_paths = 2, psis_resample = false); data, seed = 1)
    @test size(draws(p), 1) == 40 && column_names(p)[1:2] == ["lp_approx__", "lp__"]

    l = stan(m, Laplace(mode = o.output_files[1], draws = 25); data, seed = 1)
    @test size(stan_variable(l, :b)) == (25, 2)

    g = stan(m, GenerateQuantities(fitted_params = s.output_files[1]); data, seed = 2)
    @test size(draws(g), 1) == 50
    @test stan_variable(g, :theta) == stan_variable(s, :theta)[1:50]   # from the fit
    @test "yr" in column_names(g)
    @test stan_variable(g, :yr) isa Vector{Int} && stan_variable(l, :yr) isa Vector{Int}
    @test stan_variable(p, :yr) isa Vector{Int}

    pfile = joinpath(m.tmpdir, "p.json")
    write(pfile, "{\"theta\": 0.3, \"b\": [0.1, 0.2]}")
    lp = table(stan(m, LogProb(constrained_params = pfile); data))
    @test keys(lp)[3:4] == (:lp__, :g_theta) && lp.var"g_b.1" == [-0.1]

    d = stan(m, Diagnose(); data, seed = 1)
    dt = table(d)
    @test dt.param_idx == [0, 1, 2] && all(abs.(dt.error) .< 1e-5)
    @test read_diagnose(d.output_files[1]).log_prob isa Float64
    @test_throws ArgumentError draws(d)
    @test DataFrame(d).param_idx == [0, 1, 2]
    @test_throws ArgumentError inferencedata(o)
end

@group "method chaining and quap" begin
    m = StanModel("chain", """
    data { int N; array[N] int y; matrix[2, 3] X; }
    parameters { real<lower=0,upper=1> theta; vector[2] b; }
    model { y ~ bernoulli(theta); b ~ normal(0, 1); }
    generated quantities {
      real x12 = X[1, 2]; real x21 = X[2, 1];
      int yr = bernoulli_rng(theta);
    }
    """)
    data = (N = 4, y = [0, 1, 0, 1], X = [1 2 3; 4 5 6])
    fit = stan(m, Sample(num_samples = 100); data, num_chains = 3, seed = 1)
    # Matrices reach Stan by row
    @test all(==(2), stan_variable(fit, :x12)) && all(==(4), stan_variable(fit, :x21))

    # Laplace from an Optimize result; jacobian follows the optimization
    opt = stan(m, Optimize(jacobian = true); data)
    lap = stan(m, Laplace(mode = opt, draws = 50); data, seed = 1)
    @test lap.method.jacobian === true && lap.method.mode == opt.output_files[1]
    @test size(stan_variable(lap, :b)) == (50, 2)
    opt0 = stan(m, Optimize(save_iterations = true); data)
    lap0 = stan(m, Laplace(mode = opt0, draws = 10); data)
    @test lap0.method.jacobian === false && endswith(lap0.method.mode, "_mode.json")
    @test success(stan(m, Laplace(mode = (theta = 0.5, b = [0.0, 0.0]), draws = 10); data))
    @test_throws ArgumentError stan(m, Laplace(mode = fit); data)

    # Generated quantities on every chain of a fit
    gq = stan(m, GenerateQuantities(fitted_params = fit); data, seed = 2)
    @test length(gq.output_files) == 3 && size(draws(gq), 3) == 3
    @test stan_variable(gq, :theta) == stan_variable(fit, :theta)
    # On Variational draws: the mean row is left out, as for the Variational result.
    vi = stan(m, Variational(); data, seed = 1)
    gv = stan(m, GenerateQuantities(fitted_params = vi); data, seed = 2)
    @test stan_variable(gv, :theta) == stan_variable(vi, :theta)
    gq2 = stan(m, GenerateQuantities(fitted_params = fit.output_files[1:2]); data)
    @test length(gq2.output_files) == 2
    @test_throws ArgumentError stan(m, GenerateQuantities(fitted_params = fit); data, num_chains = 2)
    @test_throws ArgumentError stan(m, GenerateQuantities(fitted_params = opt); data)

    # Inits from earlier results
    pf = stan(m, Pathfinder(); data, seed = 1)
    s1 = stan(m, Sample(num_samples = 10); data, num_chains = 4, init = pf, seed = 7)
    s2 = stan(m, Sample(num_samples = 10); data, num_chains = 4, init = pf, seed = 7)
    @test length(s1.init_files) == 4 && read.(s1.init_files, String) == read.(s2.init_files, String)
    @test length(unique(read.(s1.init_files, String))) == 4
    so = stan(m, Sample(num_samples = 10); data, num_chains = 2, init = opt, chains = :processes)
    @test success(so) && read(so.init_files[1], String) == read(so.init_files[2], String)
    @test_throws ArgumentError stan(m, Sample(); data, init = stan(m, Diagnose(); data))

    # LogProb on Julia values and on draws
    lp = table(stan(m, LogProb(constrained_params = (theta = 0.3, b = [0.1, 0.2])); data))
    @test lp.g_theta == [1.2]
    lpu = table(stan(m, LogProb(unconstrained_params = [0.0, 0.1, 0.2]); data))
    @test length(lpu.lp__) == 1
    @test length(table(stan(m, LogProb(constrained_params = pf); data)).lp__) == 1000
    # A multi-chain result: one row per draw, chain 1 first. log_prob's lp
    # and Sample's lp__ differ only by a constant, so they line up row by row.
    lpf = table(stan(m, LogProb(constrained_params = fit); data))
    @test length(lpf.lp__) == 300
    δ = lpf.lp__ .- vec(draws(fit)[:, 1, :])
    @test maximum(δ) - minimum(δ) < 1e-3
    # Saved warmup is left out, as in draws(fit).
    sw = stan(m, Sample(num_warmup = 30, num_samples = 20, save_warmup = true);
              data, num_chains = 1, seed = 1)
    @test length(table(stan(m, LogProb(constrained_params = sw); data)).lp__) == 20

    # quap
    hsrc = """
    data { int N; vector[N] h; }
    parameters { real mu; real<lower=0,upper=50> sigma; }
    model { mu ~ normal(178, 20); sigma ~ uniform(0, 50); h ~ normal(mu, sigma); }
    """
    h = 154.6 .+ 7.7 .* [-1.2, 0.3, 0.9, -0.4, 1.5, 0.1, -0.8, 0.6, -1.9, 1.1,
                          0.2, -0.3, 0.7, -0.6, 1.3, -1.0, 0.4, -0.2, 0.8, -1.4]
    hdata = (N = length(h), h = h)
    q = quap("heights", hsrc; data = hdata, init = (mu = 150.0, sigma = 10.0), seed = 1)
    @test q.converged && keys(q.coef) == (:mu, :sigma) && q.names == ["mu", "sigma"]
    @test isapprox(q.coef.mu, sum(h) / length(h); atol = 0.5)   # prior pulls it a little
    @test size(q.vcov) == (2, 2) && 1 < sqrt(q.vcov[1, 1]) < 2.5
    @test size(draws(q.laplace), 1) == 4000
    @test occursin("mode", sprint(show, q))
    # From a bad start the optimizer can end on sigma's bound; the error says so.
    err = try quap("heights", hsrc; data = hdata, seed = 1); nothing catch e; e end
    @test err === nothing || (err isa StanRunError && occursin("Hint", sprint(showerror, err)))
end

@group "default chains: 4, in parallel" begin
    src = "parameters { real y; } model { y ~ std_normal(); }"
    m = StanModel("chains_default", src)
    @test build_info(m)["STAN_THREADS"] == "true" && S.threaded(m)
    r = stan(m)
    @test length(r.output_files) == 4 && r.chains == :cmdstan
    @test occursin("num_threads=4", string(r.cmds[1]))
    @test occursin("num_chains=4", string(r.cmds[1]))
    # Explicit settings win
    r = stan(m; num_chains = 2, num_threads = 1)
    @test length(r.output_files) == 2 && occursin("num_threads=1", string(r.cmds[1]))
    @test !occursin("num_threads", string(stan(m; num_chains = 1).cmds[1]))
    @test length(stan(m; chains = :processes).cmds) == 4
    # Methods without chains run once
    @test length(stan(m, Optimize()).output_files) == 1

    # Without STAN_THREADS (false must not turn it on via `ifdef`)
    u = StanModel("chains_unthreaded", src; cpp_options = Dict("STAN_THREADS" => false))
    @test u.cpp_options["STAN_THREADS"] == "" && !S.threaded(u)
    r = stan(u)
    @test r.chains == :processes && length(r.cmds) == 4      # still in parallel
    r = stan(u; chains = :cmdstan)                           # asked for: one after another
    @test r.chains == :cmdstan && length(r.output_files) == 4
    @test !occursin("num_threads", string(r.cmds[1]))
    err = try stan(u; num_threads = 4); nothing catch e; e end
    @test err isa ArgumentError && occursin("STAN_THREADS", sprint(showerror, err))
end

@group "sampler_diagnostics agrees with bin/diagnose" begin
    funnel = StanModel("funnel", """
    parameters { real y; vector[9] x; }
    model { y ~ normal(0, 3); x ~ normal(0, exp(y / 2)); }
    """)
    good = StanModel("std_normal", "parameters { real y; } model { y ~ std_normal(); }")
    for (m, kw) in ((funnel, (; seed = 1)), (good, (; seed = 1)))
        fit = stan(m; num_chains = 4, kw...)
        dg = sampler_diagnostics(fit)
        report = S.diagnose_report(fit)
        @test dg.ok == occursin("no problems detected", report)
        @test length(dg.divergent) == length(dg.ebfmi) == 4
        n = sum(dg.divergent)
        @test n == 0 ? occursin("No divergent transitions", report) :
                       occursin("$n of 4000", report)
        h = sum(dg.treedepth_hits)
        @test h == 0 ? occursin("Treedepth satisfactory", report) : occursin("$h of 4000", report)
        @test isempty(dg.high_rhat) == occursin("R-hat values satisfactory", report)
        isempty(dg.high_rhat) || @test occursin(join(dg.high_rhat, ", "), report)
    end
    funnel_dg = sampler_diagnostics(stan(funnel; num_chains = 4, seed = 1))
    @test !funnel_dg.ok && funnel_dg.max_depth == 10 && "y" in funnel_dg.high_rhat
    @test any(<(0.3), funnel_dg.ebfmi)
    # print = true shows CmdStan's report
    out = mktemp() do path, io
        redirect_stdout(() -> sampler_diagnostics(stan(good; seed = 2); print = true), io)
        flush(io); read(path, String)
    end
    @test occursin("Processing complete", out)
    # Looser thresholds clear the R̂ flags
    @test isempty(sampler_diagnostics(stan(funnel; num_chains = 4, seed = 1); rhat_max = 10).high_rhat)
    # fixed_param: no sampler columns, only R̂ and ESS
    fp = sampler_diagnostics(stan(good, Sample(algorithm = :fixed_param); num_chains = 2))
    @test fp.max_depth === nothing && isempty(fp.divergent) && isempty(fp.ebfmi)
    @test_throws ArgumentError sampler_diagnostics(stan(good, Optimize()))

    # On CSV files copied elsewhere: the same checks as on the result, with
    # saved warmup left out (the funnel fails several of them).
    fw = stan(funnel, Sample(save_warmup = true); num_chains = 4, seed = 1)
    elsewhere = mktempdir()
    files = [cp(f, joinpath(elsewhere, "chain_$i.csv")) for (i, f) in enumerate(fw.output_files)]
    @test sampler_diagnostics(files) == sampler_diagnostics(fw)
    @test sampler_diagnostics(files).num_draws == 4000
    @test length(sampler_diagnostics(files[1]).divergent) == 1
    out = mktemp() do path, io
        redirect_stdout(() -> sampler_diagnostics(files; print = true), io)
        flush(io); read(path, String)
    end
    @test occursin("Processing complete", out)
    @test_throws ArgumentError sampler_diagnostics(stan(good, Optimize()).output_files)
    @test_throws ArgumentError sampler_diagnostics(joinpath(elsewhere, "missing.csv"))
    @test_throws ArgumentError sampler_diagnostics(String[])
end

include("input_cases.jl")
end

end
