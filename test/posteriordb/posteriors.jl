# Posteriors of the PosteriorDB regression set.
#
# The small set runs on CI (weekly and by hand): fast models with varied
# variable shapes. Most have reference draws, so the Sample means are checked
# against them; the others add shapes the reference posteriors lack.
#
# `SKIP` lists methods left out for a posterior, with the reason: properties
# of the model (an optimum that does not exist, ADVI that does not converge),
# not CmdstanJ problems.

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

# Every posterior with reference draws, plus the small set's others.
full_set(pdb) = unique(vcat(
    filter(n -> has_reference(pdb, n), PosteriorDB.posterior_names(pdb)), SMALL))

const SKIP = Dict{String,Vector{Pair{Symbol,String}}}(
    "gp_pois_regr-gp_pois_regr" => [:variational =>
        "ADVI stops: 'the number of dropped evaluations has reached its maximum'"],
)
