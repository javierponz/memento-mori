import AppKit
import Foundation

private let secondsPerYear = 365.2425 * 24.0 * 60.0 * 60.0

/// Localizes an interface string. Uses Apple's standard mechanism:
/// Contents/Resources/en.lproj/Localizable.strings and es.lproj/Localizable.strings
/// inside the .app bundle (installers/macos/install.sh copies them), so the
/// system picks the language from the user's preference with no extra code.
private func L(_ key: String) -> String {
    NSLocalizedString(key, bundle: .main, comment: "")
}

private struct Baseline {
    /// English name, also used as the localization key.
    let label: String
    let years: Double
}

private let baselines: [String: Baseline] = [
    "WLD": Baseline(label: "World average", years: 73.480380292779),
    "USA": Baseline(label: "United States", years: 78.890243902439),
    "GBR": Baseline(label: "United Kingdom", years: 81.3868536585366),
    "DEU": Baseline(label: "Germany", years: 80.7926829268293),
    "ESP": Baseline(label: "Spain", years: 83.8878048780488),
    "JPN": Baseline(label: "Japan", years: 84.0363414634146),
    "IND": Baseline(label: "India", years: 72.235),
    "BRA": Baseline(label: "Brazil", years: 76.023)
]

private let countryOrder = ["WLD", "USA", "GBR", "DEU", "ESP", "JPN", "IND", "BRA"]

private func baseline(for code: String) -> Baseline {
    baselines[code] ?? baselines["WLD"]!
}

private func countryName(_ code: String) -> String {
    L(baseline(for: code).label)
}

private struct FactorOption {
    let value: String
    let years: Double
}

// No "skip" option: each factor asks for a real answer. The order of
// each list is the order shown in its control — for the sliders it is
// also the spectrum itself (sedentary -> athletic), so it cannot be
// reordered just for the convenience of the default value; the default
// value of each factor lives separately, in defaultFactors. Labels are not
// stored here: they are localized under the key "<factor>.<value>" (optionLabel).
// Sex/sleep/health are categories with no natural order (segmented control);
// exercise/alcohol/tobacco are a spectrum, hence they are sliders.
private let factorOptions: [String: [FactorOption]] = [
    "sex": [
        FactorOption(value: "male", years: -2.4),
        FactorOption(value: "female", years: 3.1)
    ],
    "sleep": [
        FactorOption(value: "stable", years: 1),
        FactorOption(value: "irregular", years: -1.2)
    ],
    "exercise": [
        FactorOption(value: "sedentary", years: -2.5),
        FactorOption(value: "light", years: -0.6),
        FactorOption(value: "moderate", years: 0.8),
        FactorOption(value: "regular", years: 2.0),
        FactorOption(value: "athletic", years: 3.4)
    ],
    "drinking": [
        FactorOption(value: "none", years: 0.6),
        FactorOption(value: "light", years: 0.3),
        FactorOption(value: "moderate", years: -0.9),
        FactorOption(value: "frequent", years: -2.1),
        FactorOption(value: "heavy", years: -3.8)
    ],
    "smoking": [
        FactorOption(value: "never", years: 1.2),
        FactorOption(value: "former", years: 0.4),
        FactorOption(value: "occasional", years: -1.6),
        FactorOption(value: "regular", years: -3.3),
        FactorOption(value: "heavy", years: -5.6)
    ],
    "health": [
        FactorOption(value: "none", years: 1),
        FactorOption(value: "managed", years: -1),
        FactorOption(value: "serious", years: -4)
    ]
]

private func optionLabel(_ factorKey: String, _ value: String) -> String {
    L("\(factorKey).\(value)")
}

// Starting point on first install and when pressing "Reset defaults":
// the most common/typical value of each scale, not necessarily the best.
private let defaultFactors: [String: String] = [
    "sex": "male", "sleep": "stable", "exercise": "moderate",
    "drinking": "light", "smoking": "never", "health": "none"
]

// Rows with a segmented control (unordered categories) versus rows with a
// slider (spectrum). The order here is the order they appear in the menu.
// The second element of each tuple is the localization key of the label.
private let segmentedFactors: [(key: String, labelKey: String)] = [
    ("sex", "Sex"), ("sleep", "Sleep"), ("health", "Health")
]
private let sliderFactors: [(key: String, labelKey: String)] = [
    ("exercise", "Exercise"), ("drinking", "Drinking"), ("smoking", "Smoking")
]

private struct Profile {
    var birthDate: Date
    var birthCountry: String
    var currentCountry: String
    var moveAge: Double
    var factors: [String: String]
    // What is shown in the menu bar. Years cannot be turned off: they are
    // the floor of the counter, and a countdown that counts nothing is not a
    // countdown. Everything else is each user's choice, from taking up three
    // characters to taking up half the bar.
    var showDays: Bool
    var showHours: Bool
    var showMinutes: Bool
    var showSeconds: Bool
    var showPercent: Bool
    var showDeathDate: Bool
}

private struct Estimate {
    let remaining: TimeInterval
    let deathDate: Date
    let lifeExpectancy: Double
    let progress: Double
}

private func clamp(_ value: Double, _ minValue: Double, _ maxValue: Double) -> Double {
    min(max(value, minValue), maxValue)
}

private func defaultBirthDate() -> Date {
    var components = DateComponents()
    components.calendar = Calendar(identifier: .gregorian)
    components.timeZone = TimeZone(secondsFromGMT: 0)
    components.year = 1992
    components.month = 6
    components.day = 19
    return components.date ?? Date()
}

private func yearsBetween(_ start: Date, _ end: Date) -> Double {
    end.timeIntervalSince(start) / secondsPerYear
}

private func addYears(_ years: Double, to date: Date) -> Date {
    date.addingTimeInterval(years * secondsPerYear)
}

/// Calendar in UTC: the birth date is stored as an absolute instant,
/// so its components must be read/written in the same time zone it was
/// built with (see defaultBirthDate), or the day shifts when the time
/// zone changes.
private func utcCalendar() -> Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    return cal
}

/// Countdown with configurable granularity. Years are the fixed base; days,
/// hours, minutes and seconds are independent of each other because the menu has
/// a separate toggle for each. The year suffix is localized (y/a); the
/// rest -d/h/m/s- is the same in English and Spanish, so it is left literal.
///
/// The percentage and the death date do not come from here: they are separate pieces
/// composed by whoever draws the bar, because each has its own toggle.
private func formatCountdown(_ secondsValue: TimeInterval, showDays: Bool, showHours: Bool,
                             showMinutes: Bool, showSeconds: Bool) -> String {
    var seconds = Int(abs(secondsValue))
    let years = Int(Double(seconds) / secondsPerYear)
    seconds -= Int(Double(years) * secondsPerYear)
    let days = seconds / 86_400
    seconds -= days * 86_400
    let hours = seconds / 3_600
    seconds -= hours * 3_600
    let minutes = seconds / 60
    seconds -= minutes * 60
    let secs = seconds

    var parts = ["\(years)\(L("unit.year"))"]
    if showDays { parts.append("\(days)d") }
    if showHours { parts.append("\(hours)h") }
    if showMinutes { parts.append("\(minutes)m") }
    if showSeconds { parts.append(String(format: "%02ds", secs)) }
    let prefix = secondsValue < 0 ? "+" : ""
    return prefix + parts.joined(separator: " ")
}

/// Minimal skull, drawn as a template image so the menu bar tints it
/// on its own in light and dark. It is not skull-and-crossbones: docs/apple-platform-plan.md
/// asks for a sober emblem, so there is only the cranium, eye sockets and jaw.
///
/// This geometry is the canonical source of the project's emblem: the same
/// path (proportions relative to width/height) is reproduced in
/// assets/skull.svg to generate the Windows .ico and any other export,
/// so that the three platforms share the same drawing as far as their
/// surface allows.
private func skullImage(height: CGFloat = 15) -> NSImage {
    let width = height * 0.80
    let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
        NSColor.black.setFill()

        let cranium = NSBezierPath(roundedRect: NSRect(x: 0, y: height * 0.28,
                                                       width: width, height: height * 0.72),
                                   xRadius: width * 0.46, yRadius: height * 0.36)
        cranium.fill()

        let jaw = NSBezierPath(roundedRect: NSRect(x: width * 0.22, y: height * 0.02,
                                                   width: width * 0.56, height: height * 0.34),
                               xRadius: width * 0.14, yRadius: height * 0.10)
        jaw.fill()

        // The eye sockets and nose are punched out in negative: that way the glyph stays
        // a single silhouette and does not depend on the background color.
        NSGraphicsContext.current?.compositingOperation = .destinationOut
        NSColor.black.setFill()

        let socket = width * 0.30
        let socketY = height * 0.50
        NSBezierPath(ovalIn: NSRect(x: width * 0.11, y: socketY,
                                    width: socket, height: socket)).fill()
        NSBezierPath(ovalIn: NSRect(x: width - width * 0.11 - socket, y: socketY,
                                    width: socket, height: socket)).fill()

        let nose = NSBezierPath()
        nose.move(to: NSPoint(x: width * 0.50, y: height * 0.50))
        nose.line(to: NSPoint(x: width * 0.38, y: height * 0.34))
        nose.line(to: NSPoint(x: width * 0.62, y: height * 0.34))
        nose.close()
        nose.fill()

        // A single central notch for the teeth: at 15 pt two notches fall
        // below the pixel and clog into a gray smudge.
        NSBezierPath(rect: NSRect(x: width * 0.47, y: 0, width: width * 0.08,
                                  height: height * 0.22)).fill()
        return true
    }
    image.isTemplate = true
    return image
}

private func reflectionText(now: Date) -> String {
    let calendar = Calendar.current
    let hour = calendar.component(.hour, from: now)
    let minute = calendar.component(.minute, from: now)
    let second = calendar.component(.second, from: now)
    let regularCount = 4
    let lateCount = 2
    let isLate = hour >= 22 || hour < 5
    let pool = isLate ? "late" : "regular"
    let count = isLate ? lateCount : regularCount
    let index = abs((minute * 7 + second * 13 + hour) % count)
    return L("quote.\(pool).\(index)")
}

// MARK: - Layout constants

private let menuWidth: CGFloat = 340
private let menuPad: CGFloat = 16
private var menuInnerWidth: CGFloat { menuWidth - menuPad * 2 }

final class MementoApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let defaults = UserDefaults.standard
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private var timer: Timer?
    private var profile: Profile
    private let dateFormatter: DateFormatter

    // Live references: the menu is built only once. Every second, or
    // when a setting changes, only the contents of these views are mutated, without
    // rebuilding the menu — rebuilding it every second would knock down a
    // slider mid-drag if the menu were open at that moment.
    private var headerBigLabel: NSTextField!
    private var headerMetaLabel: NSTextField!
    private var quoteLabel: NSTextField!
    // Live value label per control: lifestyle factors,
    // countries and the three birth date fields.
    private var valueLabels: [String: NSTextField] = [:]
    private var controlRefs: [String: NSControl] = [:]
    private var displayToggle: NSSegmentedControl!
    private var moveAgeItem: NSMenuItem?

    override init() {
        self.dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .medium
        dateFormatter.timeStyle = .none
        self.profile = MementoApp.loadProfile(defaults: defaults)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if let button = statusItem.button {
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
            button.toolTip = "Memento Mori"
            button.image = skullImage()
            button.imagePosition = .imageLeading
            button.imageHugsTitle = true
        }
        menu.delegate = self
        buildMenu()
        refreshHeader()
        statusItem.menu = menu

        // .common (not just .default) so the counter keeps ticking
        // even with the menu open: the countdown does not stop because
        // you are looking at it, which is exactly the point.
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private static func loadProfile(defaults: UserDefaults) -> Profile {
        let timestamp = defaults.object(forKey: "birthDate") as? Double
        let birthDate = timestamp.map(Date.init(timeIntervalSince1970:)) ?? defaultBirthDate()
        var factors: [String: String] = [:]
        for (key, fallback) in defaultFactors {
            factors[key] = defaults.string(forKey: key) ?? fallback
        }
        return Profile(
            birthDate: birthDate,
            birthCountry: defaults.string(forKey: "birthCountry") ?? "WLD",
            currentCountry: defaults.string(forKey: "currentCountry") ?? "WLD",
            moveAge: defaults.object(forKey: "moveAge") as? Double ?? 0,
            factors: factors,
            showDays: defaults.object(forKey: "showDays") as? Bool ?? true,
            showHours: defaults.object(forKey: "showHours") as? Bool ?? true,
            showMinutes: defaults.object(forKey: "showMinutes") as? Bool ?? true,
            showSeconds: defaults.object(forKey: "showSeconds") as? Bool ?? true,
            showPercent: defaults.object(forKey: "showPercent") as? Bool ?? true,
            // The death date starts off: it is by far the longest piece and
            // is already always visible when the menu opens.
            showDeathDate: defaults.object(forKey: "showDeathDate") as? Bool ?? false
        )
    }

    private func saveProfile() {
        defaults.set(profile.birthDate.timeIntervalSince1970, forKey: "birthDate")
        defaults.set(profile.birthCountry, forKey: "birthCountry")
        defaults.set(profile.currentCountry, forKey: "currentCountry")
        defaults.set(profile.moveAge, forKey: "moveAge")
        for (key, value) in profile.factors {
            defaults.set(value, forKey: key)
        }
        defaults.set(profile.showDays, forKey: "showDays")
        defaults.set(profile.showHours, forKey: "showHours")
        defaults.set(profile.showMinutes, forKey: "showMinutes")
        defaults.set(profile.showSeconds, forKey: "showSeconds")
        defaults.set(profile.showPercent, forKey: "showPercent")
        defaults.set(profile.showDeathDate, forKey: "showDeathDate")
    }

    private func estimate(now: Date = Date()) -> Estimate {
        let age = max(0, yearsBetween(profile.birthDate, now))
        let origin = baseline(for: profile.birthCountry)
        let residence = baseline(for: profile.currentCountry)
        let migrationWeight: Double
        if profile.birthCountry == profile.currentCountry || profile.moveAge <= 0 || profile.moveAge >= age {
            migrationWeight = 0
        } else {
            migrationWeight = clamp((age - profile.moveAge) / 20, 0, 0.65)
        }
        let baselineYears = origin.years + (residence.years - origin.years) * migrationWeight
        let offset = profile.factors.reduce(0) { sum, item in
            let options = factorOptions[item.key] ?? []
            return sum + (options.first { $0.value == item.value }?.years ?? 0)
        }
        let lifeExpectancy = clamp(baselineYears + offset, 45, 105)
        let deathDate = addYears(lifeExpectancy, to: profile.birthDate)
        return Estimate(
            remaining: deathDate.timeIntervalSince(now),
            deathDate: deathDate,
            lifeExpectancy: lifeExpectancy,
            progress: clamp(age / lifeExpectancy, 0, 1)
        )
    }

    private func tick() {
        refreshHeader()
    }

    /// Called every second and every time a setting changes. Only mutates text
    /// in views that already exist — never rebuilds the menu.
    private func refreshHeader() {
        let e = estimate()
        let pct = "\(Int(round(e.progress * 100)))%"

        // The bar shows whatever each user has chosen to show.
        var barParts = [formatCountdown(e.remaining, showDays: profile.showDays,
                                        showHours: profile.showHours,
                                        showMinutes: profile.showMinutes,
                                        showSeconds: profile.showSeconds)]
        if profile.showPercent { barParts.append(pct) }
        if profile.showDeathDate { barParts.append(dateFormatter.string(from: e.deathDate)) }
        statusItem.button?.title = " " + barParts.joined(separator: " · ")

        // The dropdown menu always shows everything: the toggles say
        // "show in the bar", so turning something off there should not hide
        // the data in the one place where it will be looked at on purpose.
        let full = formatCountdown(e.remaining, showDays: true, showHours: true,
                                   showMinutes: true, showSeconds: true)
        headerBigLabel?.stringValue = "\(full) · \(pct)"

        let origin = countryName(profile.birthCountry)
        let place = profile.birthCountry == profile.currentCountry
            ? origin : "\(origin) → \(countryName(profile.currentCountry))"
        headerMetaLabel?.stringValue = "→ \(dateFormatter.string(from: e.deathDate))  ·  \(place)"
    }

    func menuWillOpen(_ menu: NSMenu) {
        quoteLabel?.stringValue = reflectionText(now: Date())
        refreshHeader()
    }

    // MARK: - Menu construction (only once)

    private func buildMenu() {
        menu.addItem(headerItem())
        menu.addItem(quoteItem())
        menu.addItem(.separator())

        // "Born on 15 November 1990" / "Born in ESP" / "Living in GBR" /
        // "Since age 28": the four rows read as one sentence, in that
        // order, instead of as four loose settings.
        menu.addItem(sectionLabel(L("Profile")))
        menu.addItem(birthDateRow())
        menu.addItem(countryRow(labelKey: "Born in", key: "birthCountry",
                                selected: profile.birthCountry))
        menu.addItem(countryRow(labelKey: "Living in", key: "currentCountry",
                                selected: profile.currentCountry))
        let moveAge = moveAgeRow()
        moveAgeItem = moveAge
        menu.addItem(moveAge)
        updateMoveAgeVisibility()
        menu.addItem(.separator())

        menu.addItem(sectionLabel(L("Lifestyle")))
        for (key, labelKey) in segmentedFactors {
            menu.addItem(segmentedFactorRow(key: key, labelKey: labelKey))
        }
        for (key, labelKey) in sliderFactors {
            menu.addItem(sliderFactorRow(key: key, labelKey: labelKey))
        }
        menu.addItem(.separator())

        menu.addItem(displayTogglesRow())
        menu.addItem(.separator())

        let reset = NSMenuItem(title: L("Reset defaults"), action: #selector(resetDefaults), keyEquivalent: "")
        reset.target = self
        menu.addItem(reset)
        menu.addItem(.separator())

        let quit = NSMenuItem(title: L("Quit Memento Mori"), action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    private func rowContainer(height: CGFloat) -> NSView {
        NSView(frame: NSRect(x: 0, y: 0, width: menuWidth, height: height))
    }

    private func label(_ text: String, size: CGFloat = 12, weight: NSFont.Weight = .regular,
                       color: NSColor = .labelColor) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = NSFont.systemFont(ofSize: size, weight: weight)
        field.textColor = color
        return field
    }

    private func wrap(_ view: NSView) -> NSMenuItem {
        let item = NSMenuItem()
        item.view = view
        return item
    }

    private func sectionLabel(_ text: String) -> NSMenuItem {
        let container = rowContainer(height: 22)
        let field = label(text.uppercased(), size: 10, weight: .semibold, color: .tertiaryLabelColor)
        field.frame = NSRect(x: menuPad, y: 2, width: menuInnerWidth, height: 14)
        container.addSubview(field)
        return wrap(container)
    }

    private func headerItem() -> NSMenuItem {
        // The meta line can wrap to two lines (date + origin do not
        // always fit on one at this width, especially in Spanish, which
        // tends to be longer): the container must be tall enough for
        // both, or its first line gets covered by the row
        // below -exactly the bug being fixed here.
        let container = rowContainer(height: 78)
        let big = label("", size: 17, weight: .semibold)
        big.font = NSFont.monospacedDigitSystemFont(ofSize: 16, weight: .semibold)
        big.frame = NSRect(x: menuPad, y: 52, width: menuInnerWidth, height: 22)
        container.addSubview(big)
        headerBigLabel = big

        let meta = label("", size: 11, color: .secondaryLabelColor)
        meta.frame = NSRect(x: menuPad, y: 8, width: menuInnerWidth, height: 32)
        meta.lineBreakMode = .byWordWrapping
        meta.maximumNumberOfLines = 2
        meta.cell?.wraps = true
        container.addSubview(meta)
        headerMetaLabel = meta
        return wrap(container)
    }

    private func quoteItem() -> NSMenuItem {
        // Same as above: the container must cover the two lines the
        // field may wrap to, or its first line overlaps with
        // the row above.
        let container = rowContainer(height: 40)
        let field = label(reflectionText(now: Date()), size: 11, color: .secondaryLabelColor)
        field.frame = NSRect(x: menuPad, y: 2, width: menuInnerWidth, height: 34)
        field.lineBreakMode = .byWordWrapping
        field.maximumNumberOfLines = 2
        field.cell?.wraps = true
        container.addSubview(field)
        quoteLabel = field
        return wrap(container)
    }

    // MARK: - Birth date (steppers, not NSDatePicker)
    //
    // A text-style NSDatePicker needs to become first responder
    // to edit its text, and that does not work reliably
    // inside an NSMenuItem's view: the menu's tracking loop does not
    // hand it keyboard focus. Three NSSteppers (day/month/year) do not need to
    // edit text or open their own overlay, so they work
    // exactly like the Lifestyle sliders.

    /// "Born on  [15] [November] [1990]".
    ///
    /// The month is shown by name and not by number on purpose: 11/09 is 11
    /// September for a Spaniard and 9 November for an American,
    /// and this app is read in both languages. The names come from
    /// standaloneMonthSymbols, so they are already translated by the system and
    /// do not need to be maintained in the .strings.
    private func birthDateRow() -> NSMenuItem {
        let container = rowContainer(height: 30)
        let lbl = label(L("Born on"))
        lbl.frame = NSRect(x: menuPad, y: 6, width: 76, height: 18)
        container.addSubview(lbl)

        let comps = utcCalendar().dateComponents([.day, .month, .year], from: profile.birthDate)
        let currentYear = utcCalendar().component(.year, from: Date())
        let day = comps.day ?? 1
        let month = comps.month ?? 1
        let year = comps.year ?? 1990

        var x = menuPad + 76
        x = stepperField(text: String(day), value: day, x: x, valueWidth: 20, alignment: .right,
                         minVal: 1, maxVal: daysInMonth(month: month, year: year),
                         wraps: true, key: "birthDay", container: container)
        x = stepperField(text: monthName(month), value: month, x: x, valueWidth: 78, alignment: .left,
                         minVal: 1, maxVal: 12, wraps: true, key: "birthMonth", container: container)
        _ = stepperField(text: String(year), value: year, x: x, valueWidth: 34, alignment: .right,
                         minVal: 1900, maxVal: currentYear, wraps: false,
                         key: "birthYear", container: container)
        return wrap(container)
    }

    private func monthName(_ month: Int) -> String {
        let symbols = DateFormatter().standaloneMonthSymbols ?? []
        guard symbols.indices.contains(month - 1) else { return String(month) }
        return symbols[month - 1].capitalized
    }

    /// Actual days of the month: without this, setting 31 and then moving the month to February
    /// gave a 31 February that Foundation silently normalized to 3
    /// March, moving the birth date without warning.
    private func daysInMonth(month: Int, year: Int) -> Int {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        let cal = utcCalendar()
        guard let date = cal.date(from: comps),
              let range = cal.range(of: .day, in: .month, for: date) else { return 31 }
        return range.count
    }

    /// Creates the value+stepper pair for one part of the date and returns the x
    /// where the next element of the row should start.
    @discardableResult
    private func stepperField(text: String, value: Int, x: CGFloat, valueWidth: CGFloat,
                              alignment: NSTextAlignment, minVal: Int, maxVal: Int, wraps: Bool,
                              key: String, container: NSView) -> CGFloat {
        let valueLabel = label(text, size: 12)
        valueLabel.alignment = alignment
        valueLabel.frame = NSRect(x: x, y: 5, width: valueWidth, height: 18)
        container.addSubview(valueLabel)
        valueLabels[key] = valueLabel

        let stepper = NSStepper(frame: NSRect(x: x + valueWidth + 2, y: 3, width: 19, height: 22))
        stepper.minValue = Double(minVal)
        stepper.maxValue = Double(maxVal)
        stepper.valueWraps = wraps
        stepper.integerValue = value
        stepper.identifier = NSUserInterfaceItemIdentifier(key)
        stepper.target = self
        stepper.action = #selector(birthDatePartChanged(_:))
        container.addSubview(stepper)
        controlRefs[key] = stepper

        return x + valueWidth + 2 + 19 + 8
    }

    // MARK: - Country of birth / residence
    //
    // These used to be sliders, which was a misuse of the control: a country is not "between"
    // two others, so sliding from the world average to Brazil by way of
    // Germany means nothing. I did it that way only because an NSPopUpButton
    // needs to open its own menu overlaid on the menu that is already
    // tracking, and that does not work inside an NSMenuItem's view.
    //
    // The segmented control is the right control for a small, unordered
    // set: it shows all eight options at once, picks with one click and
    // does not pretend to a scale that does not exist. The segments carry the
    // World Bank code -which is the data source- and the full name of the
    // selected one is read to the right of the label.

    // makeSegmentedControl and makeSlider centralize the configuration that
    // countryRow/segmentedFactorRow and moveAgeRow/sliderFactorRow each repeated
    // on their own (style, width distribution, identifier,
    // target/action, registration in controlRefs): before, any new row had
    // to copy that whole block so as not to forget a line.

    @discardableResult
    private func makeSegmentedControl(frame: NSRect, labels: [String], selectedIndex: Int,
                                      fontSize: CGFloat, key: String, action: Selector,
                                      container: NSView) -> NSSegmentedControl {
        let seg = NSSegmentedControl(frame: frame)
        seg.segmentStyle = .rounded
        seg.segmentCount = labels.count
        seg.trackingMode = .selectOne
        seg.font = NSFont.systemFont(ofSize: fontSize)
        let segWidth = frame.width / CGFloat(labels.count)
        for (i, text) in labels.enumerated() {
            seg.setLabel(text, forSegment: i)
            seg.setWidth(segWidth, forSegment: i)
        }
        if labels.indices.contains(selectedIndex) {
            seg.selectedSegment = selectedIndex
        }
        seg.identifier = NSUserInterfaceItemIdentifier(key)
        seg.target = self
        seg.action = action
        container.addSubview(seg)
        controlRefs[key] = seg
        return seg
    }

    @discardableResult
    private func makeSlider(frame: NSRect, minValue: Double, maxValue: Double, value: Double,
                            tickMarks: Int? = nil, key: String, action: Selector,
                            container: NSView) -> NSSlider {
        let slider = NSSlider(frame: frame)
        slider.minValue = minValue
        slider.maxValue = maxValue
        slider.isContinuous = true
        slider.doubleValue = value
        if let tickMarks {
            slider.numberOfTickMarks = tickMarks
            slider.allowsTickMarkValuesOnly = true
            slider.tickMarkPosition = .below
        }
        slider.identifier = NSUserInterfaceItemIdentifier(key)
        slider.target = self
        slider.action = action
        container.addSubview(slider)
        controlRefs[key] = slider
        return slider
    }

    private func countryRow(labelKey: String, key: String, selected: String) -> NSMenuItem {
        let container = rowContainer(height: 46)

        // The label extends to x=146 and the country name starts at 170:
        // with 150 and 170 they overlapped by twelve points.
        let lbl = label(L(labelKey))
        lbl.frame = NSRect(x: menuPad, y: 26, width: 130, height: 16)
        container.addSubview(lbl)

        let valueLabel = label(countryName(selected), size: 12, color: .secondaryLabelColor)
        valueLabel.alignment = .right
        valueLabel.frame = NSRect(x: menuPad + 154, y: 26, width: menuInnerWidth - 154, height: 16)
        container.addSubview(valueLabel)
        valueLabels[key] = valueLabel

        makeSegmentedControl(frame: NSRect(x: menuPad, y: 3, width: menuInnerWidth, height: 22),
                             labels: countryOrder, selectedIndex: countryOrder.firstIndex(of: selected) ?? 0,
                             fontSize: 10, key: key, action: #selector(countryChanged(_:)), container: container)

        return wrap(container)
    }

    /// Only appears when the two countries differ: if you were born and live in the
    /// same place, the move age does not enter the calculation (the migration
    /// weight is 0), so showing the control would offer a lever
    /// that is not connected to anything.
    private func moveAgeRow() -> NSMenuItem {
        let container = rowContainer(height: 40)
        let lbl = label(L("Since age"))
        lbl.frame = NSRect(x: menuPad, y: 20, width: 220, height: 16)
        container.addSubview(lbl)

        let valueLabel = label(String(Int(profile.moveAge)), size: 12, color: .secondaryLabelColor)
        valueLabel.alignment = .right
        valueLabel.frame = NSRect(x: menuWidth - menuPad - 60, y: 20, width: 60, height: 16)
        container.addSubview(valueLabel)
        valueLabels["moveAge"] = valueLabel

        makeSlider(frame: NSRect(x: menuPad, y: 2, width: menuInnerWidth, height: 18),
                  minValue: 0, maxValue: 90, value: profile.moveAge,
                  key: "moveAge", action: #selector(moveAgeSliderChanged(_:)), container: container)

        return wrap(container)
    }

    private func segmentedFactorRow(key: String, labelKey: String) -> NSMenuItem {
        let container = rowContainer(height: 30)
        let options = factorOptions[key] ?? []
        let lbl = label(L(labelKey))
        lbl.frame = NSRect(x: menuPad, y: 6, width: 90, height: 18)
        container.addSubview(lbl)

        let selected = profile.factors[key] ?? defaultFactors[key]
        let selectedIdx = options.firstIndex(where: { $0.value == selected }) ?? 0
        makeSegmentedControl(frame: NSRect(x: menuPad + 90, y: 3, width: menuInnerWidth - 90, height: 24),
                             labels: options.map { optionLabel(key, $0.value) }, selectedIndex: selectedIdx,
                             fontSize: 11, key: key, action: #selector(segmentedFactorChanged(_:)),
                             container: container)
        return wrap(container)
    }

    private func sliderFactorRow(key: String, labelKey: String) -> NSMenuItem {
        let container = rowContainer(height: 46)
        let options = factorOptions[key] ?? []
        let selected = profile.factors[key] ?? defaultFactors[key]
        let selectedIdx = options.firstIndex(where: { $0.value == selected }) ?? 0

        let lbl = label(L(labelKey))
        lbl.frame = NSRect(x: menuPad, y: 26, width: 150, height: 16)
        container.addSubview(lbl)

        let valueLabel = label(optionLabel(key, options[selectedIdx].value), size: 12, color: .secondaryLabelColor)
        valueLabel.alignment = .right
        valueLabel.frame = NSRect(x: menuWidth - menuPad - 150, y: 26, width: 150, height: 16)
        container.addSubview(valueLabel)
        valueLabels[key] = valueLabel

        makeSlider(frame: NSRect(x: menuPad, y: 4, width: menuInnerWidth, height: 20),
                  minValue: 0, maxValue: Double(options.count - 1), value: Double(selectedIdx),
                  tickMarks: options.count, key: key, action: #selector(sliderFactorChanged(_:)),
                  container: container)

        return wrap(container)
    }

    /// Six toggles: how many countdown units are shown, plus the
    /// percentage and the death date. On two lines -label on top, control
    /// at full width below- because six segments do not fit in half a row.
    private func displayTogglesRow() -> NSMenuItem {
        let container = rowContainer(height: 48)
        let lbl = label(L("Show in menu bar"))
        lbl.frame = NSRect(x: menuPad, y: 28, width: menuInnerWidth, height: 16)
        container.addSubview(lbl)

        let segFrame = NSRect(x: menuPad, y: 3, width: menuInnerWidth, height: 24)
        let seg = NSSegmentedControl(frame: segFrame)
        seg.segmentStyle = .rounded
        seg.segmentCount = 6
        seg.trackingMode = .selectAny
        seg.font = NSFont.systemFont(ofSize: 11)
        // D/H/M/S: initials of days/hours/minutes/seconds, the same in English
        // and Spanish (día, hora, minuto, segundo). The % does not change either. Only
        // the date needs translation.
        let labels = ["D", "H", "M", "S", "%", L("toggle.date")]
        for i in 0..<labels.count {
            seg.setLabel(labels[i], forSegment: i)
            seg.setWidth(segFrame.width / CGFloat(labels.count), forSegment: i)
        }
        seg.target = self
        seg.action = #selector(displayTogglesChanged(_:))
        container.addSubview(seg)
        displayToggle = seg
        syncDisplayToggle()
        return wrap(container)
    }

    private func syncDisplayToggle() {
        let flags = [profile.showDays, profile.showHours, profile.showMinutes,
                     profile.showSeconds, profile.showPercent, profile.showDeathDate]
        for (i, on) in flags.enumerated() {
            displayToggle?.setSelected(on, forSegment: i)
        }
    }

    // MARK: - Acciones

    @objc private func resetDefaults() {
        profile = Profile(
            birthDate: defaultBirthDate(),
            birthCountry: "WLD",
            currentCountry: "WLD",
            moveAge: 0,
            factors: defaultFactors,
            showDays: true,
            showHours: true,
            showMinutes: true,
            showSeconds: true,
            showPercent: true,
            showDeathDate: false
        )
        saveProfile()
        syncControlsToProfile()
    }

    /// Reset defaults is the only place where several controls change at
    /// once from outside; instead of rebuilding the menu, the displayed value
    /// of each existing control is rewritten.
    private func syncControlsToProfile() {
        let comps = utcCalendar().dateComponents([.day, .month, .year], from: profile.birthDate)
        let month = comps.month ?? 1
        let year = comps.year ?? 1990
        (controlRefs["birthDay"] as? NSStepper)?.maxValue = Double(daysInMonth(month: month, year: year))
        for (key, value) in [("birthDay", comps.day ?? 1), ("birthMonth", month), ("birthYear", year)] {
            (controlRefs[key] as? NSStepper)?.integerValue = value
            valueLabels[key]?.stringValue = key == "birthMonth" ? monthName(value) : String(value)
        }

        for key in ["birthCountry", "currentCountry"] {
            let code = key == "birthCountry" ? profile.birthCountry : profile.currentCountry
            (controlRefs[key] as? NSSegmentedControl)?.selectedSegment = countryOrder.firstIndex(of: code) ?? 0
            valueLabels[key]?.stringValue = countryName(code)
        }

        (controlRefs["moveAge"] as? NSSlider)?.doubleValue = profile.moveAge
        valueLabels["moveAge"]?.stringValue = String(Int(profile.moveAge))
        updateMoveAgeVisibility()

        for (key, _) in segmentedFactors {
            guard let seg = controlRefs[key] as? NSSegmentedControl else { continue }
            let options = factorOptions[key] ?? []
            let selected = profile.factors[key] ?? defaultFactors[key]
            if let idx = options.firstIndex(where: { $0.value == selected }) {
                seg.selectedSegment = idx
            }
        }
        for (key, _) in sliderFactors {
            guard let slider = controlRefs[key] as? NSSlider else { continue }
            let options = factorOptions[key] ?? []
            let selected = profile.factors[key] ?? defaultFactors[key]
            let idx = options.firstIndex(where: { $0.value == selected }) ?? 0
            slider.doubleValue = Double(idx)
            valueLabels[key]?.stringValue = optionLabel(key, options[idx].value)
        }

        syncDisplayToggle()
        refreshHeader()
    }

    private func updateMoveAgeVisibility() {
        moveAgeItem?.isHidden = profile.birthCountry == profile.currentCountry
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc private func birthDatePartChanged(_ sender: NSStepper) {
        _ = sender  // the three steppers are read together from controlRefs
        let month = (controlRefs["birthMonth"] as? NSStepper)?.integerValue ?? 1
        let year = (controlRefs["birthYear"] as? NSStepper)?.integerValue ?? 1990

        // When the month or year changes, the day cap changes with it, so the
        // day stepper is readjusted and, if the chosen day no longer exists in that
        // month, it is clamped down instead of letting the date shift.
        let maxDay = daysInMonth(month: month, year: year)
        let dayStepper = controlRefs["birthDay"] as? NSStepper
        dayStepper?.maxValue = Double(maxDay)
        let day = min(dayStepper?.integerValue ?? 1, maxDay)
        dayStepper?.integerValue = day

        valueLabels["birthDay"]?.stringValue = String(day)
        valueLabels["birthMonth"]?.stringValue = monthName(month)
        valueLabels["birthYear"]?.stringValue = String(year)

        var comps = DateComponents()
        comps.day = day
        comps.month = month
        comps.year = year
        guard let date = utcCalendar().date(from: comps) else { return }
        profile.birthDate = date
        saveProfile()
        refreshHeader()
    }

    @objc private func countryChanged(_ sender: NSSegmentedControl) {
        guard let key = sender.identifier?.rawValue else { return }
        let idx = sender.selectedSegment
        guard countryOrder.indices.contains(idx) else { return }
        let code = countryOrder[idx]
        if key == "birthCountry" {
            profile.birthCountry = code
        } else if key == "currentCountry" {
            profile.currentCountry = code
        }
        valueLabels[key]?.stringValue = countryName(code)
        saveProfile()
        updateMoveAgeVisibility()
        refreshHeader()
    }

    @objc private func moveAgeSliderChanged(_ sender: NSSlider) {
        profile.moveAge = sender.doubleValue.rounded()
        valueLabels["moveAge"]?.stringValue = String(Int(profile.moveAge))
        saveProfile()
        refreshHeader()
    }

    @objc private func segmentedFactorChanged(_ sender: NSSegmentedControl) {
        guard let key = sender.identifier?.rawValue else { return }
        let options = factorOptions[key] ?? []
        let idx = sender.selectedSegment
        guard options.indices.contains(idx) else { return }
        profile.factors[key] = options[idx].value
        saveProfile()
        refreshHeader()
    }

    @objc private func sliderFactorChanged(_ sender: NSSlider) {
        guard let key = sender.identifier?.rawValue else { return }
        let options = factorOptions[key] ?? []
        let idx = Int(sender.doubleValue.rounded())
        guard options.indices.contains(idx) else { return }
        profile.factors[key] = options[idx].value
        valueLabels[key]?.stringValue = optionLabel(key, options[idx].value)
        saveProfile()
        refreshHeader()
    }

    @objc private func displayTogglesChanged(_ sender: NSSegmentedControl) {
        profile.showDays = sender.isSelected(forSegment: 0)
        profile.showHours = sender.isSelected(forSegment: 1)
        profile.showMinutes = sender.isSelected(forSegment: 2)
        profile.showSeconds = sender.isSelected(forSegment: 3)
        profile.showPercent = sender.isSelected(forSegment: 4)
        profile.showDeathDate = sender.isSelected(forSegment: 5)
        saveProfile()
        refreshHeader()
    }
}

let app = NSApplication.shared
let delegate = MementoApp()
app.delegate = delegate
app.run()
