// Assistant/ZephyrTools+Reads.swift
// Zephyr
//
// The read tools: plan, sessions, rides, fitness, FTP, readiness, zones, the library and routes.

import Foundation
import ZephyrKit

extension ZephyrTools {
    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func read(_ name: String, _ args: JSONValue, _ app: AppSession) throws -> MCPToolResult? {
        let training = app.training
        switch name {
        case "get_today": return .json(today(app))
        case "get_plan": return .json(plan(args, app))
        case "get_session":
            let id = try required(args, "session_id")
            guard let session = training.session(id: id) else { throw ToolInputError("There's no session \(id); get_plan lists them.") }
            var json = sessionJSON(session, app).objectValue ?? [:]
            if let template = session.rideTemplate { json["workout"] = workoutJSON(template, ftp: training.ftp, steps: true) }
            if let activity = training.activity(id: session.activityID) { json["ridden"] = activityJSON(activity, ftp: training.ftp) }
            return .json(.object(json))
        case "why_plan_changed": return .json(whyChanged(app))
        case "list_activities":
            let days = int(args, "days", default: 28, in: 1...365)
            let since = training.now().addingTimeInterval(-Double(days) * 86_400)
            let list = training.activities.filter { $0.startDate >= since }.reversed().prefix(int(args, "limit", default: 30, in: 1...100))
            return .json(["activities": .array(list.map { activityJSON($0, ftp: training.ftp) })])
        case "get_activity":
            let id = try required(args, "activity_id")
            guard let activity = training.activity(id: id) else { throw ToolInputError("There's no ride \(id); list_activities lists them.") }
            var json = activityJSON(activity, ftp: training.ftp).objectValue ?? [:]
            json["laps"] = .array(activity.laps.prefix(30).map { lap in
                ["start_s": .number(Double(lap.startSec)), "seconds": .number(Double(lap.durationSec)),
                 "average_power": Self.number(lap.avgPower), "average_heart_rate": Self.number(lap.avgHeartRate)]
            })
            let curve = PowerCurve.curve(for: [activity], since: .distantPast)
            json["best_power"] = .object(Dictionary(uniqueKeysWithValues: [5, 60, 300, 1200, 3600].compactMap { seconds in
                curve[seconds].map { ("\(seconds)s", Self.number($0)) }
            }))
            return .json(.object(json))
        case "get_fitness": return .json(fitness(args, app))
        case "get_ftp": return .json(ftp(app))
        case "get_zones":
            let ftp = training.ftp
            let threshold = training.profile.thresholdHeartRate
            return .json([
                "ftp": Self.number(ftp),
                "power": .array(PowerZones.all.map { zone in
                    let watts = PowerZones.watts(for: zone, ftp: ftp)
                    return ["zone": .number(Double(zone.index)), "name": .string(zone.name),
                            "watts": .string(zone.upper == nil ? "\(watts.lowerBound)+" : "\(watts.lowerBound)-\(watts.upperBound)")]
                }),
                "threshold_heart_rate": Self.number(threshold),
                "heart_rate": .array(HeartRateZones.all.map { zone in
                    ["zone": .number(Double(zone.index)), "name": .string(zone.name),
                     "bpm": .string(zone.upper.map { "\(Int(zone.lower * threshold))-\(Int($0 * threshold))" } ?? "\(Int(zone.lower * threshold))+")]
                })
            ])
        case "get_profile": return .json(profile(app))
        case "search_workouts": return .json(searchWorkouts(args, app))
        case "get_workout":
            let id = try required(args, "workout_id")
            guard let template = WorkoutLibrary.template(id: id) else { throw ToolInputError(PlanEditError.unknownWorkout.localizedDescription) }
            return .json(workoutJSON(template, ftp: training.ftp, steps: true))
        case "list_routes":
            let style = string(args, "style").flatMap(RouteStyle.init(rawValue:))
            let routes = RouteLibrary.rideable.filter { style == nil || $0.style == style }
            return .json(["routes": .array(routes.map { route in
                ["id": .string(route.id), "name": .string(route.name), "style": .string(route.style.rawValue),
                 "km": Self.number(route.lengthM / 1000, places: 1), "climbing_m": Self.number(route.gainM),
                 "link": .string(ZephyrLink.route(id: route.id).url.absoluteString)]
            })])
        default: return nil
        }
    }

    private func today(_ app: AppSession) -> JSONValue {
        let training = app.training
        var json: [String: JSONValue] = [
            "date": .string(ISO8601.day(training.now())), "weekday": .string(training.now().formatted(.dateTime.weekday(.wide))),
            "sessions": .array(training.todaysSessions.map { sessionJSON($0, app) }),
            "form": Self.number(training.form), "form_band": .string(training.formState.title),
            "fitness": Self.number(training.today?.fitness), "fatigue": Self.number(training.today?.fatigue)
        ]
        if let feeling = training.todaysFeeling { json["feeling"] = .string(feeling.title) }
        if let readiness = training.readiness {
            json["readiness"] = [
                "score": .number(Double(readiness.score)), "level": .string(readiness.level.rawValue),
                "headline": .string(readiness.headline), "advice": .string(readiness.advice), "from": .string(readiness.source),
                "factors": .array(readiness.factors.map {
                    ["title": .string($0.title), "detail": .string($0.detail), "points": .number(Double($0.points))]
                })
            ]
        }
        if let week = training.currentWeek { json["week"] = ["phase": .string(week.phase.title), "cycle": .number(Double(week.cycle)),
                                                              "week_in_cycle": .number(Double(week.weekInCycle))] }
        return .object(json)
    }

    private func plan(_ args: JSONValue, _ app: AppSession) -> JSONValue {
        let training = app.training
        let start = Calendar.training.startOfWeek(for: training.now())
        let back = Double(int(args, "weeks_back", default: 0, in: 0...8))
        let ahead = Double(int(args, "weeks_ahead", default: 1, in: 0...3))
        let weeks = training.plan.weeks.filter {
            $0.start >= start.addingTimeInterval(-back * 7 * 86_400) && $0.start <= start.addingTimeInterval(ahead * 7 * 86_400 + 3600)
        }
        return ["today": .string(ISO8601.day(training.now())), "weeks": .array(weeks.map { week in
            ["start": .string(ISO8601.day(week.start)), "phase": .string(week.phase.title), "phase_summary": .string(week.phase.summary),
             "cycle": .number(Double(week.cycle)), "week_in_cycle": .number(Double(week.weekInCycle)),
             "target_tss": Self.number(week.targetTSS), "planned_tss": Self.number(week.plannedTSS),
             "sessions": .array(week.sessions.map { sessionJSON($0, app) })]
        })]
    }

    private func whyChanged(_ app: AppSession) -> JSONValue {
        let training = app.training
        let start = Calendar.training.startOfWeek(for: training.now())
        let touched = training.plan.weeks.filter { $0.start >= start && $0.start < start.addingTimeInterval(14 * 86_400) }
            .flatMap(\.sessions).filter { $0.note != nil || $0.swap != nil || $0.status == .skipped || $0.status == .missed }
        return [
            "last_replan": .array(training.lastChanges.map { change in
                var json: [String: JSONValue] = ["what": .string(change.message)]
                if let id = change.sessionID { json["session_id"] = .string(id) }
                return .object(json)
            }),
            "changed_sessions": .array(touched.map { sessionJSON($0, app) }),
            "rules": .string("Replanning: a missed key session moves to the next free day this week with no hard day either side; a hard "
                + "unplanned ride (IF 0.85+ and 30+ TSS) or a very long one (100+ TSS) makes tomorrow easy; a planned ride at 1.5x "
                + "its load or more does too; tired turns today's hard session into an easy spin and moves it later.")
        ]
    }

    private func fitness(_ args: JSONValue, _ app: AppSession) -> JSONValue {
        let training = app.training
        let back = int(args, "days_back", default: 42, in: 0...365)
        let ahead = int(args, "days_ahead", default: 28, in: 0...28)
        func point(_ point: FitnessPoint) -> JSONValue {
            ["day": .string(ISO8601.day(point.date)), "tss": Self.number(point.tss), "fitness": Self.number(point.fitness, places: 1),
             "fatigue": Self.number(point.fatigue, places: 1), "form": Self.number(point.form, places: 1)]
        }
        return [
            "history": .array(training.fitnessSeries.suffix(back + 1).map(point)),
            "forecast": .array(training.fitnessForecast.prefix(ahead).map(point)),
            "ramp_rate_per_week": Self.number(FitnessModel.rampRate(training.fitnessSeries), places: 1),
            "form_band": .string(training.formState.title)
        ]
    }

    private func ftp(_ app: AppSession) -> JSONValue {
        let training = app.training
        let estimate = training.estimate
        var json: [String: JSONValue] = [
            "ftp": Self.number(training.ftp), "set_by_rider": .bool(training.profile.ftpOverride != nil),
            "estimate": ["eftp": Self.number(estimate.eFTP), "critical_power": Self.number(estimate.criticalPower),
                         "w_prime_j": Self.number(estimate.wPrime), "method": .string("\(estimate.method)")],
            "weekly_eftp": .array(training.ftpHistory().map { ["week": .string(ISO8601.day($0.0)), "eftp": Self.number($0.1)] }),
            "w_per_kg": Self.number(training.ftp / max(training.profile.weightKg, 1), places: 2)
        ]
        if let prediction = training.ftpPrediction {
            json["prediction"] = ["by": .string(ISO8601.day(prediction.date)), "low": Self.number(prediction.low),
                                  "high": Self.number(prediction.high), "fitness_change": Self.number(prediction.fitnessChange, places: 1),
                                  "basis": .string(prediction.basis.rawValue)]
        }
        return .object(json)
    }

    private func profile(_ app: AppSession) -> JSONValue {
        let profile = app.training.profile
        return [
            "focus": .string(profile.focus.title), "weekly_hours": Self.number(profile.weeklyHours, places: 1),
            "minutes_per_day": .object(Dictionary(uniqueKeysWithValues: Weekday.allCases.map {
                ($0.title, .number(Double(profile.minutes(on: $0))))
            })),
            "smart_trainer": .bool(profile.hasSmartTrainer), "strength_equipment": .string(profile.equipment.title),
            "strength_per_week": .number(Double(profile.strengthPerWeek)), "weight_kg": Self.number(profile.weightKg, places: 1),
            "max_heart_rate": .number(Double(profile.maxHeartRate)), "resting_heart_rate": .number(Double(profile.restingHeartRate)),
            "plans_tests": .bool(profile.includesTests), "fatigue_days": Self.number(profile.fatigueTimeConstant, places: 1),
            "nudges": ShapeTrainingModel.summary(of: profile.trainingBias).map { .string($0) } ?? .null,
            "nudge_notes": .array(app.training.nudgeNotes.map { .string($0) })
        ]
    }

    private func searchWorkouts(_ args: JSONValue, _ app: AppSession) -> JSONValue {
        let words = (string(args, "query") ?? "").lowercased().split(separator: " ").map(String.init)
        let category = string(args, "category").flatMap(WorkoutCategory.init(rawValue:))
        let most = args["max_minutes"]?.intValue ?? .max
        let least = args["min_minutes"]?.intValue ?? 0
        let ownOnly = args["own_only"]?.boolValue == true
        let pool = ownOnly ? app.training.customTemplates : app.training.customTemplates + WorkoutLibrary.all
        let found = pool.filter { template in
            let text = (template.name + " " + template.summary + " " + template.category.title).lowercased()
            let minutes = template.durationMinutes(for: .indoor)
            return (category == nil || template.category == category) && minutes <= most && minutes >= least
                && words.allSatisfy { text.contains($0) }
        }
        return ["workouts": .array(found.prefix(25).map { workoutJSON($0, ftp: app.training.ftp, steps: false) }),
                "found": .number(Double(found.count))]
    }
}
