# Posteriors of the PosteriorDB regression set.
#
# The small set runs on CI (weekly and by hand): fast models with varied
# variable shapes. Most have reference draws, so the Sample means are checked
# against them; the others add shapes the reference posteriors lack.
#
# `SKIP` lists methods left out for a posterior, with the reason: properties
# of the model (an optimum that does not exist, ADVI that does not converge),
# not CmdStan.jl problems.

const SMALL = [
    # name                                         what it adds
    "eight_schools-eight_schools_noncentered",   # array data, vector params, transformed parameters
    "arma-arma11",                               # array data, scalar params
    "garch-garch11",                             # constrained scalars
    "kidiq-kidscore_momiq",                      # vector data, linear regression
    "nes1972-nes",                               # array and vector data
    "sblrc-blr",                                 # matrix data, vector params
    "dogs-dogs",                                 # matrix data, int arrays, transformed parameters
    "low_dim_gauss_mix-low_dim_gauss_mix",       # ordered vector
    "gp_pois_regr-gp_pois_regr",                 # matrix transformed parameters
    "hmm_example-hmm_example",                   # simplex params, int array generated quantities
    "Rate_5_data-Rate_5_model",                  # generated quantities
    "earnings-logearn_interaction_z",            # vector data, several predictors
    # no reference draws:
    "Survey_data-Survey_model",                  # simplex
    "dogs-dogs_nonhierarchical",                 # cholesky_factor_corr, cov_matrix, corr_matrix
]

# Every posterior with reference draws, plus the small set's others: 61
# posteriors, about 5 minutes on a laptop once the models are built.
full_set(pdb) = unique(vcat(
    filter(n -> has_reference(pdb, n), PosteriorDB.posterior_names(pdb)), SMALL))

const ADVI_STOPS = "ADVI stops: 'the number of dropped evaluations has reached its maximum'"
const LBFGS_FAILS = "L-BFGS: non-finite gradients, line search fails"

const SKIP = Dict{String,Vector{Pair{Symbol,String}}}(
    "gp_pois_regr-gp_pois_regr" => [:variational => ADVI_STOPS],
    "diamonds-diamonds" => [:variational => ADVI_STOPS],
    "mesquite-mesquite" => [:variational => ADVI_STOPS],
    "earnings-earn_height" => [:optimize => LBFGS_FAILS * " (earnings unscaled)",
                               :pathfinder => LBFGS_FAILS * " (earnings unscaled)"],
    "kilpisjarvi_mod-kilpisjarvi" => [:optimize => LBFGS_FAILS * " (years ~2000 as predictor)"],
    "eight_schools-eight_schools_centered" => [:optimize => LBFGS_FAILS * " (funnel)"],
    "mcycle_gp-accel_gp" => [:laplace => "draws are NaN at the mode L-BFGS finds",
                             :diagnose => "finite differences differ from autodiff by more than 1e-4"],
    "hudson_lynx_hare-lotka_volterra" => [:diagnose =>
        "ODE solution: finite differences differ from autodiff by more than 1e-4"],
)
