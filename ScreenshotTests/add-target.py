from pathlib import Path
p = Path("project.yml")
p.write_text(p.read_text(encoding="utf-8").rstrip() + """

  ShotTests:
    type: bundle.ui-testing
    platform: iOS
    sources:
      - path: ScreenshotTests/ShotTests.swift
      - path: ScreenshotTests/Shots.storekit
        buildPhase: resources
    dependencies:
      - target: StrawTrueAlarm
    settings:
      base:
        GENERATE_INFOPLIST_FILE: YES
        SWIFT_VERSION: "5.9"
        IPHONEOS_DEPLOYMENT_TARGET: "17.0"

schemes:
  Shots:
    build:
      targets:
        StrawTrueAlarm: all
        ShotTests: [test]
    test:
      targets: [ShotTests]
""", encoding="utf-8")
