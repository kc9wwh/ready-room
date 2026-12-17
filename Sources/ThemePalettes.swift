import Foundation

/// Color roles for each theme. Pick one with "theme" in config.json; overrides come from "colors".
enum ThemePalettes {
    static let all: [String: [String: String]] = [
        // Titan.DS: the TheLCARS Picard palette (slate and gunmetal frames, steel blue, peach and coral).
        "titan": [
            "railTop": "#52596E", "railAtmos": "#1C3C55", "railCore": "#70778F", "railAgenda": "#52596E", "subAgenda": "#FF977B", "cap": "#9EA5BA",
            "accent": "#FF977B", "pillNow": "#FF6753", "pillNext": "#2A7193", "pill": "#70778F", "pillAllDay": "#2F3749",
            "ruleToday": "#FF977B", "ruleDay": "#52596E", "line": "#2A7193", "lineDim": "#2F3749", "info": "#41C4F7",
            "meterOk": "#37A6D1", "ok": "#58B88A", "warn": "#F6B26B", "alert": "#E7442A", "labelHi": "#9EA5BA", "text": "#D2D5DF", "dim": "#8A90A6",
            "numeral": "#F3F4F7",
        ],
        // Enterprise-G: lavender-gray and navy frames, sky-blue linework, orange accents.
        "enterprise": [
            "railTop": "#6F7796", "railAtmos": "#2C4A78", "railCore": "#4F5674", "railAgenda": "#6F7796", "subAgenda": "#F0643C", "cap": "#9AA1BD",
            "accent": "#FF7A45", "pillNow": "#F0643C", "pillNext": "#3F7FD0", "pill": "#5C6383", "pillAllDay": "#2B3046",
            "ruleToday": "#FF7A45", "ruleDay": "#3F7FD0", "line": "#3F7FD0", "lineDim": "#2C3C5C", "info": "#6FB8F0",
            "meterOk": "#4A9AE8", "ok": "#5CCB9B", "warn": "#FFB347", "alert": "#FF4F2E", "labelHi": "#B7BDD6", "text": "#E6E9F5", "dim": "#949AB8",
            "numeral": "#E6E9F5",
        ],
        // Grayscale: Titan.DS with the color drained out.
        "grayscale": [
            "railTop": "#8A8A8A", "railAtmos": "#5C5C5C", "railCore": "#6E6E6E", "railAgenda": "#8A8A8A", "subAgenda": "#D0D0D0", "cap": "#A8A8A8",
            "accent": "#FFFFFF", "pillNow": "#F2F2F2", "pillNext": "#BDBDBD", "pill": "#6E6E6E", "pillAllDay": "#3C3C3C",
            "ruleToday": "#E0E0E0", "ruleDay": "#7A7A7A", "line": "#9A9A9A", "lineDim": "#4A4A4A", "info": "#D6D6D6",
            "meterOk": "#CFCFCF", "ok": "#CFCFCF", "warn": "#FFFFFF", "alert": "#FFFFFF", "labelHi": "#C8C8C8", "text": "#F2F2F2", "dim": "#9A9A9A",
            "numeral": "#F2F2F2",
        ],
        // Outline: the frame drawn as strokes; only the current event is solid.
        "outline": [
            "railTop": "#E8E8E8", "railAtmos": "#9A9A9A", "railCore": "#9A9A9A", "railAgenda": "#E8E8E8", "subAgenda": "#9A9A9A", "cap": "#9A9A9A",
            "accent": "#FFFFFF", "pillNow": "#F2F2F2", "pillNext": "#E8E8E8", "pill": "#8A8A8A", "pillAllDay": "#5A5A5A",
            "ruleToday": "#E8E8E8", "ruleDay": "#8A8A8A", "line": "#9A9A9A", "lineDim": "#5A5A5A", "info": "#D6D6D6",
            "meterOk": "#E0E0E0", "ok": "#E0E0E0", "warn": "#FFD27A", "alert": "#FF6A4D", "labelHi": "#C8C8C8", "text": "#F2F2F2", "dim": "#9A9A9A",
            "numeral": "#F2F2F2",
        ],
        // Picard: red, blue and gray.
        "picard": [
            "railTop": "#DB3C3C", "railAtmos": "#4F7BFF", "railCore": "#868AA6", "railAgenda": "#A8232B", "subAgenda": "#868AA6", "cap": "#868AA6",
            "accent": "#FF7457", "pillNow": "#DB3C3C", "pillNext": "#4F7BFF", "pill": "#868AA6", "pillAllDay": "#4C4F66",
            "ruleToday": "#4F7BFF", "ruleDay": "#2A4DB8", "line": "#4F7BFF", "lineDim": "#2A4DB8", "info": "#A6BEFF",
            "meterOk": "#4F7BFF", "ok": "#5BC49A", "warn": "#FFB347", "alert": "#FF7457", "labelHi": "#C6C9DA", "text": "#EEF1FF", "dim": "#A9AECA",
            "numeral": "#EEF1FF",
        ],
    ]
}
