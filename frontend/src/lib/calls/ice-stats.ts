/** The nominated ICE pair and its local candidate type, once the browser reports them. */
export function selectedIcePair(report: RTCStatsReport) {
  let pairId: string | undefined;
  report.forEach((e) => { if (e.type === "transport" && e.selectedCandidatePairId) pairId = e.selectedCandidatePairId; });
  let pair: RTCIceCandidatePairStats | undefined;
  report.forEach((e) => {
    if (e.type === "candidate-pair" && (e.id === pairId || (!pairId && e.nominated && e.state === "succeeded"))) pair = e as RTCIceCandidatePairStats;
  });
  let type: string | undefined;
  report.forEach((e) => { if (pair && e.id === pair.localCandidateId) type = e.candidateType; });
  return { pair, type };
}
