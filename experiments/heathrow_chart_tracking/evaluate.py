# SUBSTANTIVE: evaluate whether feature matching preserves runway selections
# when a known paper chart is viewed from different camera poses.
"""Score a standalone OpenCV experiment using the pinned NATS chart raster."""

import argparse
import json
from pathlib import Path

import cv2
import numpy as np


FRAME_WIDTH, FRAME_HEIGHT = 800, 600
CHART_WIDTH_METRES = 0.24
FOCAL_LENGTH_PIXELS = 720
CAMERA = np.array([
    [FOCAL_LENGTH_PIXELS, 0, FRAME_WIDTH / 2],
    [0, FOCAL_LENGTH_PIXELS, FRAME_HEIGHT / 2],
    [0, 0, 1],
], dtype=float)
# Interior segments labeled from the reference raster, in chart pixels.
RUNWAYS = {
    "09L": np.float32([[250, 175], [815, 173], [815, 183], [250, 186]]),
    "09R": np.float32([[250, 469], [815, 465], [815, 476], [250, 480]]),
}
TAPS = np.float32([
    [300, 181], [530, 181], [755, 178],
    [300, 474], [530, 474], [755, 471],
    [530, 329],
])
EXPECTED = ["09L"] * 3 + ["09R"] * 3 + [None]
# Each pose is (yaw degrees, roll degrees, depth metres, lateral offset
# metres, brightness multiplier). Rendering and scoring use these values.
VIEWS = [
    ("Front", (0, 0, 0.38, 0, 1.00)),
    ("Tilt", (34, 0, 0.36, 0.005, 1.00)),
    ("Closer", (15, 4, 0.27, 0.002, 0.88)),
    ("Shadow", (22, -7, 0.34, 0, 0.56)),
    ("Partly covered", (12, 3, 0.36, 0, 0.88)),
    ("Away", (0, 0, 0.38, 0.42, 0.94)),
    ("Return", (-20, 7, 0.36, 0, 1.00)),
]


def render_view(chart, label, pose):
    height, width = chart.shape[:2]
    corners = np.float32([[0, 0], [width - 1, 0], [width - 1, height - 1], [0, height - 1]])
    chart_plane = np.column_stack((
        (corners[:, 0] / (width - 1) - 0.5) * CHART_WIDTH_METRES,
        (corners[:, 1] / (height - 1) - 0.5) * CHART_WIDTH_METRES * height / width,
        np.zeros(4),
    ))
    yaw, roll, depth, offset, brightness = pose
    rotate_yaw = cv2.Rodrigues(np.deg2rad([0.0, yaw, 0.0]))[0]
    rotate_roll = cv2.Rodrigues(np.deg2rad([0.0, 0.0, roll]))[0]
    projected = cv2.projectPoints(
        chart_plane, cv2.Rodrigues(rotate_roll @ rotate_yaw)[0],
        np.array([offset, 0.0, depth]), CAMERA, None,
    )[0].reshape(-1, 2).astype(np.float32)
    chart_to_frame = cv2.getPerspectiveTransform(corners, projected)
    view = cv2.warpPerspective(
        chart, chart_to_frame, (FRAME_WIDTH, FRAME_HEIGHT), borderValue=(77, 83, 80)
    )
    if label == "Shadow":
        view = (view * np.linspace(0.65, 1.0, FRAME_WIDTH)[None, :, None]).astype(np.uint8)
    view = (brightness * view).astype(np.uint8)
    if label == "Partly covered":
        cv2.rectangle(view, (160, 100), (400, 300), (80, 82, 74), -1)
    return view, chart_to_frame


def estimate_chart_pose(view, sift, reference_keypoints, reference_descriptors):
    # The estimator receives only image pixels and features of the chart.
    keypoints, descriptors = sift.detectAndCompute(cv2.cvtColor(view, cv2.COLOR_BGR2GRAY), None)
    if descriptors is None or len(descriptors) < 2:
        return None
    pairs = cv2.BFMatcher().knnMatch(reference_descriptors, descriptors, k=2)
    matches = [pair[0] for pair in pairs if len(pair) == 2
               and pair[0].distance < 0.71 * pair[1].distance]
    if len(matches) < 18:
        return None
    origin = np.float32([reference_keypoints[match.queryIdx].pt for match in matches])
    observed = np.float32([keypoints[match.trainIdx].pt for match in matches])
    estimate, inliers = cv2.findHomography(origin, observed, cv2.RANSAC, 2.5)
    if estimate is None or inliers is None or inliers.sum() < 18:
        return None
    return estimate


def project(points, matrix):
    return cv2.perspectiveTransform(points.reshape(-1, 1, 2), matrix).reshape(-1, 2)


def runway_at(chart_point):
    for label, region in RUNWAYS.items():
        if cv2.pointPolygonTest(region, tuple(map(float, chart_point)), False) >= 0:
            return label
    return None


def evaluate(chart):
    sift = cv2.SIFT_create(nfeatures=2200)
    reference = sift.detectAndCompute(cv2.cvtColor(chart, cv2.COLOR_BGR2GRAY), None)
    results = []
    for label, pose in VIEWS:
        view, truth = render_view(chart, label, pose)
        estimate = estimate_chart_pose(view, sift, *reference)
        row = {"view": label, "chart_found": estimate is not None}
        if label != "Away":
            truth_points = project(TAPS, truth)
            selected = [None] * len(TAPS)
            if estimate is not None:
                touches = np.rint(truth_points)
                selected = [runway_at(point) for point in project(touches, np.linalg.inv(estimate))]
                errors = np.linalg.norm(project(TAPS, estimate) - truth_points, axis=1)
                row["max_projection_error_pixels"] = float(round(float(errors.max()), 2))
            row["selected"] = selected
            row["correct_taps"] = (
                sum(actual == expected for actual, expected in zip(selected, EXPECTED))
                if estimate is not None else 0
            )
            row["tap_count"] = len(TAPS)
        results.append(row)
    return {
        "opencv_version": cv2.__version__,
        "expected_taps_per_visible_view": EXPECTED,
        "correct_taps": sum(row.get("correct_taps", 0) for row in results),
        "tap_count": sum(row.get("tap_count", 0) for row in results),
        "views": results,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("chart", type=Path, help="NATS chart rasterized at 1200 pixels wide")
    args = parser.parse_args()
    chart = cv2.imread(str(args.chart))
    if chart is None or chart.shape[:2] != (798, 1200):
        parser.error("expected the pinned chart raster at 1200 × 798 pixels")
    cv2.setNumThreads(2)
    cv2.setRNGSeed(17)
    result = evaluate(chart)
    print(json.dumps(result, indent=2))
    away = next(row for row in result["views"] if row["view"] == "Away")
    if result["correct_taps"] != result["tap_count"] or away["chart_found"]:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
