import Foundation
import SwiftUI

struct AppPreferences: DynamicProperty {
    @AppStorage("subject") var subject = "行测"
    @AppStorage("minutes") var minutes = 25
    @AppStorage("subjects") private var savedSubjects = "行测\n申论\n英语\n数学"
    @AppStorage("customMinutes") var customMinutes = 90
    @AppStorage("foxName") var foxName = "阿凝"
    @AppStorage("dailyGoalHours") var dailyGoal = 4.0
    @AppStorage("goalHours") var goalHours = 500.0
    @AppStorage("examName") var examName = ""
    @AppStorage("examDate") private var examDateValue = 0.0
    @AppStorage("examDay") private var examDay = ""
    @AppStorage("cameraEnabled") var cameraEnabled = true
    @AppStorage("chimeEnabled") var chime = true
    @AppStorage("whiteNoise") var noise = AmbientSound.off
    @AppStorage("breakMinutes") var breakMinutes = 5
    @AppStorage("reminderTone") var reminderTone = "温柔"
    @AppStorage("onboarded") var onboarded = false
    @AppStorage("foxCoat") var coat = "snow"
    @AppStorage("cushion") var cushion = "plain"
    @AppStorage("ornament") var ornament = "none"

    var subjects: [String] { savedSubjects.split(separator: "\n").map(String.init) }
    var examDate: Date? {
        PracticeRules.date(forDayKey: examDay, calendar: Calendar(identifier: .gregorian))
            ?? (examDateValue == 0 ? nil : Date(timeIntervalSince1970: examDateValue))
    }

    func setExamDate(_ date: Date?) {
        examDay = date.map { PracticeRules.dayKey(for: $0, calendar: Calendar(identifier: .gregorian)) } ?? ""
        examDateValue = date?.timeIntervalSince1970 ?? 0
    }

    func migrateExamDate() {
        if examDay.isEmpty, let examDate { setExamDate(examDate) }
    }

    func addSubject(_ value: String) {
        let name = String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(12))
        guard !name.isEmpty, !name.contains(where: \.isNewline) else { return }
        if !subjects.contains(name) { savedSubjects = (subjects + [name]).joined(separator: "\n") }
        subject = name
    }

    @discardableResult
    func removeSubject(_ name: String) -> Bool {
        let remaining = subjects.filter { $0 != name }
        guard let first = remaining.first, remaining.count < subjects.count else { return false }
        if subject == name { subject = first }
        savedSubjects = remaining.joined(separator: "\n")
        return true
    }

    func reset() {
        subject = "行测"
        minutes = 25
        savedSubjects = "行测\n申论\n英语\n数学"
        customMinutes = 90
        foxName = "阿凝"
        dailyGoal = 4
        goalHours = 500
        examName = ""
        setExamDate(nil)
        cameraEnabled = true
        chime = true
        noise = .off
        breakMinutes = 5
        reminderTone = "温柔"
        coat = "snow"
        cushion = "plain"
        ornament = "none"
        onboarded = false
    }
}

enum AmbientSound: String, CaseIterable, Identifiable {
    case off, rain, pages, wind
    var id: Self { self }
    var title: String {
        switch self {
        case .off: return "白噪音"
        case .rain: return "雨打芭蕉"
        case .pages: return "翻书声"
        case .wind: return "风铃"
        }
    }
    var next: Self {
        let sounds = Self.allCases
        return sounds[((sounds.firstIndex(of: self) ?? 0) + 1) % sounds.count]
    }
}
