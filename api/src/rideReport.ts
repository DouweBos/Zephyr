// `POST /api/ride-report`: the ride summary's report for a finished ride, saved or not (its body is an ActivityUpload).
// Types only, from the engine's own record so the backend's answer and the clients can't drift.
import type { RideReport } from "@zephyr/engine";

export type RideReportAnswer = RideReport;
