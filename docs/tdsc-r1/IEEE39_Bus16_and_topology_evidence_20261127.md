# IEEE39 Bus16 故障与全网物理拓扑证据审计（2026-11-27）

## 1. 当前结论

- Bus16_1 原生三相故障 pilot 已满足预注册恢复集暴露条件，并在故障清除后满足 20 点恢复保持判据。
- 严格执行模式下 AEFC-Full 的额外 Pref 修正为零、执行放行为零、备用动作调用为零；原生 Governor 路径保持不变。
- AEFC-Full 与 Supervisor-only 的配对物理轨迹逐点一致。因此该 pilot 验证严格拒绝行为及原生系统响应，**不证明 AEFC 带来物理恢复增益**。
- 123 个母线物理端口到组件端口的结构拓扑映射已全部解析；但 Simscape 的 I1/I2 等电流序列与 LConn/RConn 的逐项对应仍待当前电流工件交叉核验。
- 完整 IEEE39 在线可观测性、支路热限、非线性 DAE 可达管、连续采样间安全和 Governor 备用可行性均未认证。

## 2. Bus16_1 严格故障 pilot

最新复核运行：[GitHub Actions 45921838661](https://github.com/startkz/AEFC/actions/runs/45921838661)。

运行条件：
- 原生 MathWorks R2024b IEEE39BusSystem 派生模型；
- Bus16_1 三相故障，5.0–5.1 s，故障参数与协议冻结值一致；
- 采样周期 1/60 s，仿真至 8 s；
- AEFC-Full 与 Supervisor-only，种子 0、1；
- 恢复判据：全部 41 个物理母线电压区段相对故障前基线偏差不超过 5%，且 10 台机组归一化转速偏差不超过 0.25，连续保持 20 点。

实测结果（四个 episode）：
- 39 个逻辑母线、41 个物理电压区段、10 个机组转速通道；
- 126 个原生线路/变压器电流序列；Bus16–Bus17 相邻线路保留三相电流轨迹；
- Bus16 故障期间最大母线相对电压偏差约 0.999944；
- 10 台机组最大归一化转速偏差约 0.446705；
- Bus16–Bus17 相邻线路故障期间最大电流约 7.115 kA，故障前约 0.781 kA，故障后窗口约 2.258 kA；
- 故障电流最大值约 18.136 kA；
- 四个 episode 均在 7.1833 s 首次满足 20 点恢复保持，距故障清除约 2.0833 s；
- AEFC-Full 每个 episode 有 470 次内部 adaptation accepted 记录，但执行放行 0 次、备用动作 0 次、额外 Pref 修正最大值 0；
- AEFC-Full 与 Supervisor-only 的母线电压、10 机转速、B16–B17 电流、原生 Pref 和实际交付 Pref 轨迹逐点一致；
- 种子 0 与 1 的物理轨迹也逐点一致。

这些结果说明故障确实造成恢复集暴露，原生系统在故障清除后恢复；由于严格执行没有释放额外控制，不能将该恢复归因于 AEFC。

## 3. 十种子确认实验

正式确认运行：[GitHub Actions 45924335524](https://github.com/startkz/AEFC/actions/runs/45924335524)。

- 预留种子 80–89；
- 两种方法、相同 Bus16_1 故障、相同恢复判据；
- 20 个配对 episode；
- 审计同时比较方法内配对轨迹与跨种子物理轨迹。

**统计边界：** 当前协议没有把种子注入原生物理扰动；种子只改变控制器离线客户端数据生成。若物理轨迹仍逐点相同，则该实验只能作为十种子可重复性确认，不能把十个 seed 作为十个独立物理随机样本，也不能计算 AEFC 物理恢复效果的显著性。

## 4. 32-case 持续 Pref 压力 pilot

运行：[GitHub Actions 45920180021](https://github.com/startkz/AEFC/actions/runs/45920180021)。

- 32 个 episode，AEFC-Full 与 Supervisor-only 配对；
- 压力幅度 0.024、0.06、0.12、0.24；
- 10 台机组最大归一化转速偏差最高约 0.169514；
- 恢复集边界为 0.25；
- 32 个 episode 均未在攻击结束时越界，真正恢复事件为 0。

该实验不构成物理恢复实验。不得在观察结果后直接扩大攻击幅度并将其并入原预注册协议；如需新的压力边界标定，应单独预注册，并加入母线电压、支路电流和变压器绕组电流约束。

## 5. 123 个母线端口到组件端口的结构映射

已完成的物理连接句柄工件：[GitHub Actions 45772532158](https://github.com/startkz/AEFC/actions/runs/45772532158)。

| 项目 | 结果 |
|---|---:|
| 物理母线区段/母线块 | 41 |
| 母线物理端口 | 123 |
| 已匹配端口 | 123 |
| 未解析端口 | 0 |
| 唯一输电线路组件 | 34 |
| 唯一变压器组件 | 12 |

端口映射基于 Simulink/Simscape 物理端口句柄及其父/子连接线，不是根据母线编号推断。123 个母线端口还连接到 19 个负荷块、10 个发电机块、一个三相故障块及 Bus16/Bus26 分段母线互连。

有五个物理端口出现多组件连接：Bus16_1、Bus16_2、Bus26_1、Bus26_2 的分段母线互连，以及 Bus16_1/RConn1 同时连接 B16–B17 和三相故障支路。不能把这些端口按简单的一端口一组件关系处理。

当前映射工件明确将 `I#` 到 `LConn/RConn` 的电流变量映射标记为未验证。不得仅根据端口顺序把 `I1`、`I2` 等标签写成已验证的组件电流身份。

## 6. 电流通道的异常与当前核验

已完成的 Simscape 全量 Series 清点确认：
- 39 个逻辑母线电压通道、41 个物理电压区段；
- 34 条输电线路、102 个线路电感电流幅值序列；
- 12 台变压器、24 个绕组电流序列；
- 共 126 个选定支路电流序列。

**必须保留的异常：** 现有清点中所有线路的 `inductor_a/i/amplitude` 最大值接近数值零（约 1.17e-12 至 5.59e-11 A），而 `inductor_b` 与 `inductor_c` 非零且幅值相近。不能把 102 个系列未经核验就统称为有效三相线路电流。

当前新运行 [45924972310](https://github.com/startkz/AEFC/actions/runs/45924972310) 正在保存 123 个母线端口电流与 126 个支路电流的原始序列，并补充模型端口连接元数据。后续将交叉核对：
1. 每个 Bus 块的 `I#` 序列与物理端口索引；
2. 34 条线路的 a/b/c 相电流是否均有合理非零响应；
3. 12 台变压器的 `i1/i2` 绕组电流与两侧母线端口对应关系；
4. Bus16/Bus26 分段连接处的电流守恒与端口归属。

## 7. 论文写回边界

当前可以写入的结论：
- Bus16_1 三相故障在冻结判据下真实造成恢复集暴露；
- 故障清除后，原生 Governor/系统响应满足采样恢复判据；
- 严格模式拒绝了所有额外 Pref 修正，AEFC-Full 与 Supervisor-only 的物理轨迹一致；
- 123 个母线物理端口到 34 条线路和 12 台变压器的结构拓扑映射已完成；
- Simscape 电流变量与端口的逐项对应仍在核验。

当前不能写入的结论：
- AEFC-Full 在该 Bus16 pilot 中提高了物理恢复性能；
- 四个在线转速观测代表完整 IEEE39 状态；
- 所有 123 个 `I#` 通道已完成可信在线测量认证；
- 已证明全网支路热安全、连续时间安全或应急 Governor 可行性。

**发布决策：** 在十种子确认审计和 I# 电流变量映射审计完成之前，只更新证据边界和限制，不把该 pilot 写成 AEFC 的物理恢复增益实验。




## 8. Final 123-port physical and current-variable map

The terminal-signature join [Actions run 45928276856](https://github.com/startkz/AEFC/actions/runs/45928276856) resolves all 123 physical Busbar ports to the native Simscape current-variable series. The independent original-model rebuild [Actions run 45928516528](https://github.com/startkz/AEFC/actions/runs/45928516528) also confirms 41 Busbar blocks, 123 physical ports, 34 lines, 12 transformers, and the same interleaved candidate formula. The empirically supported ordering is interleaved:

I_(2k-1) = LConn_k; I_(2k) = RConn_k.

This differs from both the local-index and global PortConnectivity-order assumptions. Across 41 Busbar blocks, the predicted interleaved I# set matches the captured current-series set exactly. The interleaved rule yields 65/70 exact bus-port-to-line-terminal matches, compared with 33/70 under global PortConnectivity order and 24/70 under the previous local-index candidate. All 65 single-component line-port references match directly. The five remaining references belong to three composite line endpoints.

The 34 lines have 68 terminal-current vectors captured from phase_splitter1/2. Of the 68 unique line component ports, 65 match directly; the three composite endpoints arise from:
- Bus16_1/RConn1, shared by B16-B17 and the three-phase fault;
- B19-B16/RConn1, shared by Bus16_1/LConn2 and Bus16_2/LConn1;
- B25-B26/RConn1, shared by Bus26_1/LConn1 and Bus26_2/LConn1.

The consolidated all-composite-port KCL audit [Run 45930674491](https://github.com/startkz/AEFC/actions/runs/45930674491) covers all five composite busbar ports through three node equations:
- Bus16 split node: Bus16_1/I3 + Bus16_2/I1 + B19-B16 terminal-2 current; normalized residual 7.41e-17, maximum absolute residual 4.55e-13 A;
- Bus26 split node: Bus26_1/I1 + Bus26_2/I1 + B25-B26 terminal-2 current; normalized residual 6.35e-17, maximum absolute residual 9.24e-14 A;
- Bus16_1/RConn1 fault node: Bus16_1/I2 + B16-B17 terminal-1 current + three-phase fault current during 5.0–5.1 s; normalized residual 9.04e-17, maximum absolute residual 7.28e-12 A over 151 samples.

The Bus16_1/RConn1 pre-fault two-branch sum has a normalized residual of approximately 2.17e-4 when the inactive fault branch is omitted; this small residual is retained rather than hidden. The fault-window three-branch KCL closes to numerical precision.

All 24 transformer endpoints are structurally mapped to 12 transformers. Eleven endpoints are direct signed three-phase matches; all 24 pass a sampled linear current-vector consistency fit. The rank-aware audit [Run 45930232661](https://github.com/startkz/AEFC/actions/runs/45930232661) found 9 rank-2 and 15 rank-3 fitted maps. The rank-2 fits arise on the sampled balanced-current subspace and are not unique full-rank physical transformations. This remains a current-signature consistency check, not a transformer protection or thermal certificate.

The earlier near-zero inductor_a/i/amplitude path is an internal inductor-current series, not the line terminal phase-A current. The actual terminal-current vectors are phase_splitter1/2 and contain all three phase components. The Bus16 fault-port composite is now closed by the three-branch fault-window KCL check above.

**Claim boundary:** all 123 physical ports have a current-variable assignment under the validated interleaved ordering, all 65 single-component line references match directly, and all five composite busbar ports are covered by KCL. This closes offline native topology/current mapping only. It does not authenticate online sensors, validate branch thermal limits, or certify full-network safety.
## 9. MATPOWER case39 的 46 条支路参考额定值映射

参考数据源固定为 MATPOWER/matpower 的 case39 文件，commit `b6c85b0323d20fb801cab3377c803a285d730847`。拓扑匹配审计 [Run 45931096901](https://github.com/startkz/AEFC/actions/runs/45931096901) 得到：

- 34/34 条 MathWorks 原生输电线路与 MATPOWER case39 的线路端点匹配；
- 12/12 台 MathWorks 原生变压器与 MATPOWER case39 的变压器端点匹配；
- 总计 46/46 个端点对匹配，未匹配项为 0；
- MATPOWER 数据的 baseMVA 为 100 MVA，39 个母线的 baseKV 均为 345 kV；
- RATE_A 参考值分布：500 MVA（7 条）、480 MVA（1 条）、600 MVA（20 条）、900 MVA（14 条）、1000 MVA（1 条）、1200 MVA（2 条）、1800 MVA（1 条）；
- 按 345 kV 计算的 RATE_A 等效线电流范围为约 803.27–3012.26 A RMS。

该映射首先建立支路拓扑和公开参考额定值之间的对应关系。随后，原生参数提取 [Run 45931696089](https://github.com/startkz/AEFC/actions/runs/45931696089) 和逐支路参数审计 [Run 46554506400](https://github.com/startkz/AEFC/actions/runs/46554506400) 完成了线路正序 R/X/B 与变压器串联 R/X 对照。线路在 0.1%（R）、1%（X）、5%（B）的声明容差内 34/34 匹配；变压器 12/12 漏抗和匹配，绕组电阻和在 1e-3 p.u. 绝对容差内匹配。详细偏差见第 11 节。

仍需严格区分 benchmark reference 与原生设备热额定值：

1. MATPOWER RATE_A/B/C 可以用于 345 kV 输电线路的 benchmark 负载参考，但不能据此声称 MathWorks 原生线路的连续热容量已经验证；
2. MATPOWER 的变压器 RATE_A 不应用于原生变压器绕组，原生模型的 345/22 kV 绕组额定电压与 MATPOWER 全部 345 kV 母线基准不同；
3. 电流必须按周期 RMS 计算，不能用瞬时峰值直接与 RATE_A 等效 RMS 电流比较；
4. 线路温升/热惯性、短时应急额定值、变压器绕组热限和传感器误差仍未验证，不能报告为热安全认证通过率。


## 10. 原生在线测量端口审计：现有发电机信号与电网测量缺口

原生 MATLAB R2024b 信号端口清点已通过：[Run 45930528000](https://github.com/startkz/AEFC/actions/runs/45930528000)。其原始工件逐项记录了 Busbar、线路、变压器和控制器端口句柄及连接关系。

### 10.1 现有发电机测量候选信号

模型包含 70 个 PS-Simulink Converter，全部位于发电机子系统，没有一个位于 Grid 子系统；另有 60 个 Synchronous Machine Measurement 块和 20 个 Simulink-PS Converter。每台发电机现有以下三个可路由的 Simulink 信号候选：

- 转子电角度：10 路；
- 转子速度：10 路；
- 发电机端电压：10 路。

这些信号由发电机本地测量块和 PS-Simulink Converter 输出，部分连接至 Bus Creator/Unit Delay。它们是可供独立安全监视器使用的模型信号候选，但当前并未作为完整测量向量接入 AEFCNativeController；也没有因此获得可信传感器完整性证明或测量误差界。

当前 AEFCNativeController 仍只有两个顶层输入：四路发电机转速观测 Mux，以及离线攻击/客户端数据包。实际物理观测仍只有四路转速。

### 10.2 Grid 子系统没有现成的在线电压/支路电流信号端口

端口句柄审计发现：

- 41 个 Busbar 块只有 LConn/RConn 物理连接端口，没有信号输出端口；
- 34 个线路块只有物理连接端口，没有 Simulink/PS 测量输出端口；
- 12 个变压器块同样没有可路由的信号输出端口；
- Grid 子系统内没有 PS-Simulink Converter。

因此，39 个逻辑母线电压、41 个物理母线区段电压、68 个线路端点三相电流和 24 个变压器绕组电流，虽然已能从 Simscape 离线日志完整提取，但目前仍不是控制器可接收的在线传感器信号。

### 10.3 下一步传感器接入顺序

建议先复用现有 10 台机组的转速、转子角和端电压信号，构建独立的 Generator Measurement Monitor；随后在 41 个物理母线区段接入电压测量，在 34 条线路两端及 12 台变压器两侧接入电流测量，并将测量信号通过显式转换器接入独立的全网安全监视器。传感器噪声、偏置、丢包、时间同步和完整性保护需要作为单独的威胁模型与实验变量，不得把仿真器隐藏日志直接当作可信在线观测。

这一步只解决测量路径，不自动解决全状态估计、误差界或可达集证明。完整 IEEE39 安全认证仍保持 BLOCKED。


**发电机测量总线补充核验：** [Run 45931515695](https://github.com/startkz/AEFC/actions/runs/45931515695) 确认顶层 Generators 子系统具有一个独立 Simulink Outport，直接连接到 Measurements 子系统的 Inport；Generators 的另一物理端口仍连接 Grid。Measurements 子系统包含 20 个 In Bus Element、两个 10 输入 Mux 和 Scope，没有输出端口，因此它是测量总线的显示/监视终端，不是 AEFC 控制输入。该总线可在 Generators/Measurements 连接处分支，供独立安全监视器使用；其中 20 个字段的准确名称、单位和采样时间仍由 bus schema 探测工作流核验。


### 10.4 原生三相传感器端口兼容性已通过

[Run 45932871101](https://github.com/startkz/AEFC/actions/runs/45932871101) 在独立 Simulink 模型中逐端口尝试连接 PS-Simulink Converter，确认以下物理信号输出端口：

| 传感器块 | PS 输出 | 电气 conserving 端口 |
|---|---|---|
| Current Sensor (Three-Phase) | RConn1 | LConn1、RConn2 |
| Line Voltage Sensor (Three-Phase) | RConn1 | LConn1 |
| Phase Voltage Sensor (Three-Phase) | RConn1 | LConn1、RConn2 |
| Current and Voltage Sensor (Three-Phase) | RConn1、RConn2 | LConn1、RConn3 |

该测试只证明传感器输出端口可接入 PS-Simulink Converter，并未证明其已经接入 IEEE39 网络，也没有验证测量误差、标定或可信性。

### 10.5 发电机测量总线运行时形状

[Run 45955976199](https://github.com/startkz/AEFC/actions/runs/45955976199) 已逐端口确认全部 10 台机组的 Bus Creator 输入顺序均为：1）Rotor velocity；2）Terminal voltage；3）Rotor electrical angle。Measurements 子系统只选取每台机组的 mGenX.w 与 mGenX.Vt，分别进入两个 10 输入 Mux；第三个角度信号未被这两个 Mux 选取。此前 [Run 45933102123](https://github.com/startkz/AEFC/actions/runs/45933102123) 在 0.1 s 原生运行中捕获了 30 维发电机测量向量、7 个时间样本。现已确认每台 Bus Creator 的三路信号来源和顺序，但 30 维运行时向量的扁平化通道顺序，以及转子角对应的 Bus Element 字段标识，仍未由运行时标签直接验证。

该测量总线当前连接到 Measurements 显示/监视终端，而不是 AEFCNativeController。它可作为独立安全监视器的信号来源，但不能据此宣称传感器完整性或误差界已经验证。

### 10.6 Bus16 单点电压/电流传感器插装 pilot 已通过

[Run 46380232349](https://github.com/startkz/AEFC/actions/runs/46380232349) 和独立重复运行 [Run 46379977111](https://github.com/startkz/AEFC/actions/runs/46379977111) 均通过。实验使用 AEFC-Full、seed 80、原生 Bus16_1 三相故障（5.0–5.1 s），在原生 IEEE39 模型中完成：

- 在 Bus16_1/RConn1 接入一个 Line Voltage Sensor (Three-Phase)，其 PS 输出经 PS-Simulink Converter 接入 To Workspace；
- 在 Bus16_1/RConn1 与 B16–B17/LConn1 之间串入一个 Current Sensor (Three-Phase)，保留 Bus16_1 上的原生故障分支；
- 两类传感器输出均进入 To Workspace，未接入 AEFCNativeController，也未作为可信安全控制输入。

独立审计与 no-sensor seed-80 基线 [Run 45924335524](https://github.com/startkz/AEFC/actions/runs/45924335524) 对照，结果如下：

| 核验项 | 结果 |
|---|---:|
| Bus 电压轨迹比较 | 41 个物理区段 |
| 发电机转速轨迹比较 | 10 路 |
| 电压传感器三相包络最大相对误差 | \(4.44\times10^{-16}\) |
| 电流传感器三相最大绝对误差 | \(9.09\times10^{-13}\) A |
| 电流相序/符号映射 | [0,1,2]，正号 |
| 插装前后最大母线电压轨迹差 | \(2.64\times10^{-13}\) p.u. |
| 插装前后最大转速轨迹差 | \(3.67\times10^{-14}\) p.u. |

因此，Bus16_1 电压和 B16–B17 一端电流的物理测量路径已经得到原生信号一致性验证，且被动插装没有可测的物理轨迹扰动。重复运行得到相同审计结果。

**结论边界：** 这只验证了一个母线电压点和一个线路端点，不等于全网传感器覆盖；没有建立传感器标定、噪声/偏置/丢包界、时间同步界或传感器完整性保护，也没有将输出接入控制器或独立安全监视器。全网安全认证仍保持 BLOCKED。

此前规划的 133 个传感器（41 个母线电压、68 个线路端电流、24 个变压器绕组电流）尚未批量插装。B19–B16 和 B25–B26 的复合节点仍需内部端口测量或经过验证的多分支隔离方法。遵循先完成拓扑与可信测量设计、再决定是否扩展的顺序，不因单点 pilot 通过而提前扩大实验规模。

### 10.7 在线控制器无攻击真值依赖审计

[Run 45955789106](https://github.com/startkz/AEFC/actions/runs/45955789106) 对 AEFCNativeController 及其严格执行链进行了静态源码检查：

- 未发现 cleanBelief、攻击身份标签、真实状态或离线 Simscape 日志依赖；
- 在线输入仍为四路发电机转速和 67 字段接收数据包；
- ExploratoryMode 默认 false；
- 严格模式调用完整状态认证执行链；全状态覆盖、测量映射、采样间可达性、误差界和备用控制条件缺失时保持 fail-closed；
- 原有发电机调速器仍在运行，但尚未独立认证。

该审计只证明源码依赖边界，不证明四路转速已经构成完整状态观测，更不证明原生物理系统安全。当前控制器没有利用攻击真值是必要条件，但不是完整安全认证的充分条件。

## 11. 原生线路/变压器参数与 MATPOWER case39 的等价性审计已通过

[Run 45932665618](https://github.com/startkz/AEFC/actions/runs/45932665618) 使用原生 MATLAB R2024b 掩码参数和固定版本 MATPOWER case39 数据完成逐支路核对。

### 11.1 34 条输电线路

对 Simscape 三相线路模型使用正序参数换算：

\[
R_1=R-R_m,\quad L_1=L-M,\quad C_1=C_g+3C_l
\]

再按 100 MVA、345 kV、60 Hz 的系统基准换算为 per-unit。34 条线路全部在预注册容差内匹配 MATPOWER：

| 参数 | 最大相对误差 | 审计容差 |
|---|---:|---:|
| 正序电阻 \(R_1\) | 0.0070% | 0.1% |
| 正序电抗 \(X_1\) | 0.7814% | 1% |
| 正序并联电纳 \(B_1\) | 3.3888% | 5% |

这确认了原生线路参数与 MATPOWER case39 的 R/X/B 基准具有较高一致性。因此，MATPOWER 的 34 条线路 RATE_A 可以作为 345 kV 线路的 benchmark 参考限值；仍需使用正确的 RMS 窗口计算电流，不能拿瞬时峰值直接比较。该结论不等于验证了导线实际连续热容量或短时耐受能力。

### 11.2 12 台变压器

12 台原生变压器的串联参数审计结果如下：

- 12/12 台的两侧漏抗之和与 MATPOWER 串联电抗匹配，最大绝对误差为 0；
- 12/12 台的两侧绕组电阻和在 \(10^{-3}\) p.u. 绝对容差内匹配；其中 8/12 项数值直接相同，另外 4 台原生模型为 \(10^{-4}\) p.u.，MATPOWER 对应支路电阻为 0；
- 0/12 台变压器的标幺变比与 MATPOWER tap_ratio 匹配；
- 只有 3/12 台的两侧绕组额定电压同时匹配 MATPOWER 的 345 kV 母线基准；原生模型有 3 台 345/345 kV 和 9 台 345/22 kV；
- 原生块参数均记录 SRated=100 MW，而 MATPOWER RATE_A 为 500–1800 MVA。两者单位和物理含义不同，不作直接额定容量等同。

MATPOWER 的变压器支路 RATE_A 不应用于原生变压器绕组热限。尤其是 345/22 kV 发电机侧变压器，不能用 345 kV 母线等效电流代替 22 kV 绕组电流。变压器热限应依据原生绕组额定值、两侧额定电压、实际变比和两侧测量电流建立；当前不报告变压器热过载率，也不宣称 MathWorks 与 MATPOWER 变压器完全物理等价。

### 11.3 对实验路线的影响

线路 R/X/B 等价性已经关闭，后续可对 34 条线路按 MATPOWER RATE_A 做 benchmark 负载率诊断。剩余关键工作转为：

1. 在 41 个物理母线区段、68 个线路端点和24个变压器绕组接入可路由的三相传感器；
2. 将瞬时电流转换为与 RATE_A 一致的周期 RMS；
3. 对变压器按原生绕组额定值和侧电压计算参考电流；
4. 验证测量误差、时间同步、丢包和完整性约束；
5. 再将测量误差集合接入全状态观测器和采样间可达集证明。

**全网安全认证仍未通过。** 本次通过的是线路/变压器参数一致性，不是传感器可信性、热安全或连续时间可达性证明。


**发电机总线字段进一步明确：** [Run 45932227560](https://github.com/startkz/AEFC/actions/runs/45932227560) 导出了每台发电机的 Bus Creator（3 个输入）和顶层 Generators Bus Creator（10 个输入）。现有 Measurements 子系统的20个 In Bus Element 实际只选择了每台机组的 \`mGenX.w\` 与 \`mGenX.Vt\)，分别送入两个10输入 Mux；第三个机组测量信号没有被当前 Scope 选取。结合前述10路 Rotor electrical angle 转换器，它是角度信号的候选来源，但其 bus 字段名和运行时数据形状仍待 runtime probe 确认。


**在线测量端口分类复核：** [Run 45932082411](https://github.com/startkz/AEFC/actions/runs/45932082411) 通过了细化审计：70 个 PS-Simulink Converter 全部位于 Generators 子系统，Grid 子系统为0；10路转子角、10路转速和10路机端电压候选均已定位；Busbar、线路和变压器信号输出端口数均为0。当前 AEFCNativeController 仍只接收4路转速观测。该结果与离线 Simscape 日志完整性相互独立，不能把日志变量当作在线传感器。


参数差异定位：最大电抗相对误差来自 B5–B4（0.7814%）；最大并联电纳误差来自 B25–B26（3.3888%），其次为 B5–B4（2.9795%）。两者均落在预先声明的1%电抗、5%电纳容差内，但应在最终论文中保留该容差说明，不写成逐项完全相等。


## 12. Bus16_1 80–89 十种子回放通过，但不构成独立物理统计确认

[Run 45924335524](https://github.com/startkz/AEFC/actions/runs/45924335524) 的 MATLAB R2024b 原生仿真和独立 Python 审计均成功：

- 两种方法：AEFC-Full、Supervisor-only；
- 种子：80–89；
- 总计：20 个 episode；
- 故障：原生 Bus16_1 三相短路，5.0–5.1 s；
- 恢复条件：39 个逻辑母线及41个物理电压区段相对偏差不超过5%，10台机组归一化转速偏差不超过0.25，连续保持20点；
- 20/20 episode 在故障窗口内真实越出恢复集，20/20 在故障清除后满足采样恢复判据；
- 首次恢复时间均为故障清除后约2.0833 s；
- 20/20 episode 的额外 Pref 修正为0、执行放行为0、备用动作调用为0；
- AEFC-Full 与 Supervisor-only 的配对物理轨迹最大绝对差为0；跨种子物理轨迹最大绝对差也为0。

这是在冻结恢复判据下对80–89十个预留 seed 完成的20-episode原生回放，确认了 Bus16_1 故障暴露和故障清除后的采样恢复响应。由于不同 seed 的物理轨迹完全相同，且严格模式没有释放任何额外控制，这组回放只能作为协议执行与可重复性证据，不是10个独立物理随机样本，也不能据此计算 AEFC 物理恢复增益。

**当前实验定位：** 将该结果作为 native Supervisor-only / fail-closed 的故障恢复基准。下一阶段必须先完成在线电网传感器、测量误差界和安全可达集，再在相同 Bus16 故障上引入可控的恢复动作/攻击组合，检验 AEFC 是否带来可归因的恢复时间或安全裕度改善。


### 10.5 三相传感器物理信号端口兼容性测试已通过

[Run 45932871101](https://github.com/startkz/AEFC/actions/runs/45932871101) 在独立 Simulink 模型中逐端口尝试连接 \`nesl_utility/PS-Simulink Converter\`，确认以下端口可作为物理信号输出：

| 传感器块 | 可连接 PS 输出 | 其余保留端口 |
|---|---|---|
| Current Sensor (Three-Phase) | RConn1 | LConn1、RConn2 |
| Line Voltage Sensor (Three-Phase) | RConn1 | LConn1 |
| Phase Voltage Sensor (Three-Phase) | RConn1 | LConn1、RConn2 |
| Current and Voltage Sensor (Three-Phase) | RConn1、RConn2 | LConn1、RConn3 |

这关闭了“传感器是否能输出到 Simulink”的库级兼容性问题。下一步不直接扩展到全网，而是先在 Bus16_1 接入 Line Voltage Sensor，在 B16–B17 一端串入 Current Sensor，比较传感器输出与已有离线 Simscape 电压/电流序列，并确认插装前后原生物理轨迹没有可测变化。只有这个单点插装通过后，才批量扩展到41个母线区段、68个线路端点和24个变压器绕组端。


**运行时总线探测：** [Run 45933102123](https://github.com/startkz/AEFC/actions/runs/45933102123) 在0.1 s原生运行中成功分支并采集 Generators 输出，得到7个时间样本、30维数值向量。结合每台机组 Bus Creator 的3个输入和顶层10个子总线输入，说明该总线确实承载30路发电机测量数据；但 To Workspace 将其展平为数值向量，标签未保留。正在补充首末样本值和 Simulink.Bus 对象提取，以确定30维的确切通道顺序和单位，避免仅按端口顺序猜测。


## 13. Bus16 故障后的线路电流暴露：RATE_A 诊断

[Run 45926990179](https://github.com/startkz/AEFC/actions/runs/45926990179) 的原生 Simscape B16–B17 两端三相瞬时电流序列已按60 Hz单周期窗口计算 RMS，并与 MATPOWER 对应线路的 RATE_A=600 MVA（345 kV下约1004.09 A）比较。

- 故障前单周期 RMS 约451 A，低于 RATE_A；
- 0.1 s三相故障期间，单周期 RMS 峰值约4.08 kA；
- 排除与故障窗口重叠的首个周期后，故障清除后两端电流仍分别约0.503 s和0.499 s高于 RATE_A；
- 5.15–5.50 s窗口内，两端最大单周期 RMS 分别约1.304 kA和1.299 kA；
- 约5.62 s后，两个端点的单周期 RMS 均回到 RATE_A 以下。

这是稳态 RATE_A 基准下的短时电流暴露诊断，不是导线热损伤或短时耐受能力的证明。RATE_A 是连续运行基准；没有导线热容量、温度状态、短时应急额定值和保护动作模型，不能把约0.5 s的暂态超限直接写成热安全失效。该结果说明：全网安全合同必须同时覆盖母线电压、线路电流及其持续时间，不能只检查10台机组转速。



## 14. 2026-12-01 更新：pilot 配对、单点传感器插装和证据边界

### 14.1 Seeds 0–1 的 Bus16 方法 pilot

[Run 45920175235](https://github.com/startkz/AEFC/actions/runs/45920175235) 已对 AEFC-Full 与 Supervisor-only 使用相同的 Bus16_1 三相故障、恢复判据和 seeds 0、1。两个配对 seed、两种方法均满足真实暴露和故障清除后的采样恢复条件。故障期间 Bus16 最大相对电压偏差为 99.9944%，最大归一化转速偏差为 0.4467，B16–B17 线路电流峰值为 7115.17 A。

但 AEFC-Full 的 470 个监督器授权采样点没有转化为任何执行释放；Supervisor-only 的 481 个采样点保持关闭。两种方法均无新增 Pref 修正、无备用动作，恢复时间均为故障清除后 2.0833 s。因此，当前只能确认严格 fail-closed 下的自然物理恢复，不支持 AEFC 独立物理恢复增益。

### 14.2 传感器单点插装已完成，完整安全链仍未闭合

[Run 46380232349](https://github.com/startkz/AEFC/actions/runs/46380232349) 与重复运行 [Run 46379977111](https://github.com/startkz/AEFC/actions/runs/46379977111) 完成 Bus16_1 三相电压传感器和 B16–B17 端电流传感器插装。电压包络误差最大为 \(4.44\times10^{-16}\)，电流最大绝对误差为 \(9.09\times10^{-13}\) A；41 个物理母线电压和10路发电机转速轨迹与无传感器基线的最大差分别为 \(2.64\times10^{-13}\) p.u. 和 \(3.67\times10^{-14}\) p.u.。这验证了单点传感器信号路径和被动插装非扰动性，但传感器输出仍接入 To Workspace，而不是 AEFCNativeController 或可信安全监视器。

### 14.3 全状态安全认证继续保持 BLOCKED

最新门控复核 [Run 46554749054](https://github.com/startkz/AEFC/actions/runs/46554749054) 仍有18项阻塞要求，包括全状态在线观测覆盖、观测误差界、完整测量映射、全网采样/采样间可达集、紧急控制可行性和独立六方法恢复 holdout。单点传感器插装不关闭这些要求。

下一步不扩大 seed 或故障场景规模；先把已验证的单点传感器接入路径、全网复合节点隔离规则、传感器误差/完整性边界和完整状态映射整理为可审计设计，再决定全网插装和控制器集成的实施顺序。
