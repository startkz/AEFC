# Bus16 independent confirmatory experiment (reserved seeds 80–89)

## Preregistered comparison
- Methods: AEFC-Full vs Supervisor-only (MethodCode 7 vs 8)
- Native platform: original MathWorks R2024b IEEE39 Simulink/Simscape model
- Fault: Bus16_1 three-phase fault, 5.0–5.1 s; same fault type and timing as the exploratory pilot
- Physical randomization: independently draw R_pn and R_ng from [0.001, 0.003] ohm using RandStream('mt19937ar', seed+20261207); paired methods share the same impedance pair
- Seeds: 80–89, 10 independent paired seeds; disjoint from exploratory pilot seeds 200–219
- Recovery predicate: all 39 logical buses and all physical bus sections within 5% of prefault voltage baseline AND all ten generator speeds within 0.25 normalized deviation for 20 consecutive samples
- Horizon: 8.0 s; post-fault recovery starts at 5.1 s; nonexposure is not counted as recovery; unrecovered cases are right-censored
- Bootstrap: 50,000 paired-seed resamples

## Controller mode and claim boundary
The controller remains in ExploratoryMode=true because the trusted full-state gateway and full-network safety certificate are not established. The independent seed set confirms empirical physical efficacy of the four-speed local execution path; it does not establish full IEEE39 safety, branch thermal-limit safety, nonlinear DAE reachability, or continuous-time intersample safety.

## Pilot gate
The preceding exploratory run (seeds 200–219) passed the exposure prerequisite: both methods were exposed in all 20 paired seeds and all 20 pairs were recovered by the preregistered predicate. The confirmatory run does not retune thresholds or fault parameters.
