//
//  CSVExporter.swift
//  TrackSense
//
//  Copyright 2026 luthree
//  Licensed under the Apache License, Version 2.0. See LICENSE for the full text.
//

import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// Serializes a recording to CSV.
///
/// The point of this file is not the feature — it is producing the calibration data the
/// provisional thresholds in `Thresholds.swift` still need. So it errs on the side of
/// writing more than is strictly needed: the raw axes *and* the derived magnitude, the
/// variance the detector actually computed, and the state it produced.
enum CSVExporter {

    /// `mark` is empty on almost every row. It carries `depart`, `braking`, or `stop` on
    /// the single sample a button press landed on — what the carriage was actually doing,
    /// against the `state` the provisional detector inferred. A row where the two
    /// disagree is the whole reason this file exists.
    static let header = "elapsed_s,x_g,y_g,z_g,magnitude_g,gravity_x_g,gravity_y_g,gravity_z_g,vertical_acceleration_g,horizontal_acceleration_g,rotation_rate_x_rad_s,rotation_rate_y_rad_s,rotation_rate_z_rad_s,rotation_rate_magnitude_rad_s,attitude_quaternion_x,attitude_quaternion_y,attitude_quaternion_z,attitude_quaternion_w,magnetic_field_x_uT,magnetic_field_y_uT,magnetic_field_z_uT,magnetic_field_calibration_accuracy,variance,state,mark"

    static func csv(from samples: [ClassifiedSample]) -> String {
        var lines = [String]()
        lines.reserveCapacity(samples.count + 1)
        lines.append(header)

        for entry in samples {
            let sample = entry.sample
            // `String(format:)` with no locale formats POSIX-style, so the decimal
            // separator stays "." on a device set to a comma locale.
            lines.append(
                String(
                    format: "%.4f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%ld,%.8f,%@,%@",
                    sample.timestamp,
                    sample.x,
                    sample.y,
                    sample.z,
                    sample.magnitude,
                    sample.gravityX,
                    sample.gravityY,
                    sample.gravityZ,
                    sample.verticalAcceleration,
                    sample.horizontalAcceleration,
                    sample.rotationRateX,
                    sample.rotationRateY,
                    sample.rotationRateZ,
                    sample.rotationRateMagnitude,
                    sample.attitudeQuaternionX,
                    sample.attitudeQuaternionY,
                    sample.attitudeQuaternionZ,
                    sample.attitudeQuaternionW,
                    sample.magneticFieldX,
                    sample.magneticFieldY,
                    sample.magneticFieldZ,
                    sample.magneticFieldCalibrationAccuracy,
                    entry.variance,
                    entry.state.csvValue,
                    entry.mark?.rawValue ?? ""
                )
            )
        }

        return lines.joined(separator: "\n") + "\n"
    }

    static func filename(startedAt date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return "TrackSense-\(formatter.string(from: date)).csv"
    }
}

/// A recording, wrapped so `ShareLink` can hand it to the share sheet.
///
/// The samples are captured up front but the CSV text is only built when the share sheet
/// actually asks for it — serializing tens of thousands of rows on every `body` evaluation
/// would be pointless work.
///
/// A `FileRepresentation` rather than a `DataRepresentation` because the filename matters:
/// these exports get compared against handwritten arrival times later, so they need to
/// arrive named by timestamp. `DataRepresentation.suggestedFileName` would do the same job
/// but is iOS 17+.
struct MotionCSVFile: Transferable {
    let filename: String
    let samples: [ClassifiedSample]

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { file in
            SentTransferredFile(try file.writeToTemporaryDirectory())
        }
    }

    func writeToTemporaryDirectory() throws -> URL {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("TrackSenseExports", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let url = directory.appendingPathComponent(filename)
        try Data(CSVExporter.csv(from: samples).utf8).write(to: url, options: .atomic)
        return url
    }
}
