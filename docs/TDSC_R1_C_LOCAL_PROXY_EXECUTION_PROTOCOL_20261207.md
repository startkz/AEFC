# TDSC-R1 Table C: local four-speed proxy gate-to-execution replay

- Date: 2026-12-07
- Native platform: MathWorks R2024b original IEEE39-derived Simulink/Simscape plant
- Mode: exploratory local-proxy execution (ExploratoryMode=true)
- Methods: AEFC-Full (MethodCode 7) and AEFC-no-Gate (MethodCode 4)
- Scenarios: physical (3) and joint (4)
- Seeds: 300–319, 20 paired seeds
- Downstream held Pref attack: 0.024, equal to the configured local-proxy upper bound
- Stop time: 3 s; sample period 1/60 s; 181 sampled points per episode

The comparison follows the same native plant, same seed-indexed deterministic attack tape, same one-step four-speed affine execution checker, and same post-shield command path. It records risk-gate authorization, dangerous proposals, proxy-domain admission/refusal, backup selection, actual delivered Pref, and sampled four-/ten-generator-speed outcomes.

The proxy checker uses candidate four-speed measurement-error and prediction-residual budgets in configs/ieee39_unpriv_r1.json. These budgets are not independently calibrated or validated as full IEEE39 state bounds. The checker is one-step only; it does not implement hold-interval or nonlinear DAE reachability. Thus this experiment can support a software/Simulink gate-to-actuation functional result within a four-speed surrogate, but not a full-network safety certificate or continuous-time safety claim.
