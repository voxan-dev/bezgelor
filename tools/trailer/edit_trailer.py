#!/usr/bin/env python3
"""
Cut the server's trailer from a recording of `/c script cinematic trailer`.

Usage: python3 -I tools/trailer/edit_trailer.py RECORDING OUT.mp4 --freeze SECONDS [--start SECONDS]
           [--slow 5] [--rewind 8] [--logo PNG] [--size 1920x1080] [--fps 60]

The recording plays from --start and slows down over the last --slow seconds of film time before it stands still on the
frame at --freeze (a time in the recording), while it loses its colour. Then black, the logo, and the same recording backwards:
from the still, black and white, faster and faster and in colour again, to its first frame. The sound follows the picture's
speed as a tape does.

Needs ffmpeg and ffprobe, and nothing but Python's own library.

How the speed changes. The slowdown takes `slow` seconds, in which the speed falls evenly from 1 to 0, so it covers slow / 2
seconds of the recording: after u seconds of it the recording has moved on by u - u*u / (2 * slow). The rewind of a recording of
length S takes `rewind` seconds and gains speed evenly from 0: after u seconds it stands S * (u / rewind)**2 before the still.
Video and sound use the same two formulas, the video solved for the time at which a frame is shown (ffmpeg's setpts).
"""
import argparse
import array
import math
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
LOGO = os.path.join(HERE, "..", "..", "apps", "bezgelor_portal", "priv", "static", "images",
                    "bezgelor_logotype_b_squash.png")
RATE = 48000
CHANNELS = 2
STILL = 0.5       # the frozen picture, before it fades to black
TO_BLACK = 0.4
BLACK = 0.6       # black before the logo
LOGO_TIME = 3.4   # with its fades
FROM_BLACK = 0.4  # the still comes back
END_FADE = 0.5


def slow_position(u, slow):
    """How far the recording has moved on `u` seconds into the slowdown."""
    u = min(max(u, 0.0), slow)
    return u - u * u / (2 * slow)


def rewind_position(u, rewind, length):
    """How far before the still the rewind stands after `u` seconds."""
    return length * min(max(u / rewind, 0.0), 1.0) ** 2


def slow_pts(length, slow):
    """setpts for the first pass: real time, then the slowdown (`slow_position` solved for u)."""
    turn = length - slow / 2
    ramp = "%.6f+%.6f*(1-sqrt(max(0,1-(T-%.6f)/%.6f)))" % (turn, slow, turn, slow / 2)
    return "setpts='if(lt(T,%.6f),T,%s)/TB'" % (turn, ramp)


def rewind_pts(length, rewind):
    """setpts for the rewind before it is reversed (`rewind_position` solved for u, counted from the other end)."""
    return "setpts='%.6f*(1-sqrt(max(0,1-T/%.6f)))/TB'" % (rewind, length)


def timeline(length, slow, rewind):
    """The seconds at which each part begins, and the whole length."""
    still = length + slow / 2
    black = still + STILL + TO_BLACK
    logo = black + BLACK
    back = logo + LOGO_TIME
    return {"slow": length - slow / 2, "still": still, "black": black, "logo": logo, "back": back,
            "rewind": back + FROM_BLACK, "end": back + FROM_BLACK + rewind}


def video_filter(length, slow, rewind, size, fps):
    width, height = size
    cut = timeline(length, slow, rewind)
    fit = ("scale=%d:%d:force_original_aspect_ratio=increase,crop=%d:%d,setsar=1" % (width, height, width, height))
    first = cut["black"]
    logo_width = int(min(width * 0.8, height * 1.3))
    return ";".join([
        "[0:v]setpts=PTS-STARTPTS,%s,split[a][b]" % fit,
        "[a]%s,fps=%s,tpad=stop_mode=clone:stop_duration=%.3f,trim=duration=%.6f,"
        "hue=s='clip(1-(t-%.6f)/%.6f,0,1)',fade=t=out:st=%.6f:d=%.3f,format=yuv420p[forward]"
        % (slow_pts(length, slow), fps, STILL + TO_BLACK + 1, first, cut["slow"], slow * 0.9, first - TO_BLACK, TO_BLACK),
        # Only the frames the rewind shows are kept, so `reverse` holds a few hundred of them and not the recording.
        "[b]%s,fps=%s,trim=duration=%.6f,reverse,setpts=PTS-STARTPTS,"
        "tpad=start_mode=clone:start_duration=%.3f:stop_mode=clone:stop_duration=1,trim=duration=%.6f,"
        "hue=s='clip((t-%.6f)/%.6f,0,1)',fade=t=in:st=0:d=%.3f,fade=t=out:st=%.6f:d=%.3f,format=yuv420p[backward]"
        % (rewind_pts(length, rewind), fps, rewind, FROM_BLACK, FROM_BLACK + rewind, FROM_BLACK, rewind * 0.7, FROM_BLACK,
           FROM_BLACK + rewind - END_FADE, END_FADE),
        # The logo over its own glow, coming a little nearer all the while.
        "[1:v]format=rgba,scale=%d:-1,split[l][g]" % logo_width,
        "[g]pad=iw+400:ih+400:200:200:color=black@0,gblur=sigma=45,colorchannelmixer=aa=0.55[glow]",
        "[glow][l]overlay=(W-w)/2:(H-h)/2:format=auto,"
        "scale=w='trunc(iw*(0.92+0.08*t/%.3f)/2)*2':h=-2:eval=frame,fade=t=in:st=0:d=0.8:alpha=1,"
        "fade=t=out:st=%.3f:d=0.5:alpha=1[sign]" % (LOGO_TIME, LOGO_TIME - 0.5),
        "color=black:s=%dx%d:r=%s:d=%.3f[dark]" % (width, height, fps, BLACK + LOGO_TIME),
        "[sign]setpts=PTS+%.3f/TB[sign]" % BLACK,
        "[dark][sign]overlay=(W-w)/2:(H-h)/2:eof_action=pass,setsar=1,format=yuv420p[title]",
        "[forward][title][backward]concat=n=3:v=1[v]"])


def tape(samples, position):
    """The stereo frame at the fractional frame `position` of `samples` (interpolated)."""
    at = int(position)
    part = position - at
    here = at * CHANNELS
    if at < 0 or here + 2 * CHANNELS > len(samples):
        return 0.0, 0.0
    return (samples[here] + (samples[here + 2] - samples[here]) * part,
            samples[here + 1] + (samples[here + 3] - samples[here + 1]) * part)


def soundtrack(samples, length, slow, rewind):
    """The recording's sound (interleaved stereo) at the picture's speed, with silence for the still and the logo."""
    cut = timeline(length, slow, rewind)
    turn = int(cut["slow"] * RATE)
    out = samples[:turn * CHANNELS]
    out.extend([0] * (turn * CHANNELS - len(out)))
    for i in range(int(cut["still"] * RATE) - turn):
        u = i / RATE
        level = min(1.0, 4 * (1 - u / slow))
        left, right = tape(samples, (cut["slow"] + slow_position(u, slow)) * RATE)
        out.append(int(left * level))
        out.append(int(right * level))
    out.extend([0] * (int(cut["rewind"] * RATE) * CHANNELS - len(out)))
    for i in range(int(rewind * RATE)):
        u = i / RATE
        level = min(1.0, 4 * u / rewind, (rewind - u) / END_FADE) * 0.8
        left, right = tape(samples, (length - rewind_position(u, rewind, length)) * RATE)
        out.append(int(left * level))
        out.append(int(right * level))
    return out


def run(*command, **options):
    return subprocess.run(command, check=True, **options)


def probe(path):
    """(seconds, whether it has sound)"""
    seconds = run("ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", path,
                  capture_output=True, text=True).stdout.strip()
    sound = run("ffprobe", "-v", "error", "-select_streams", "a", "-show_entries", "stream=index", "-of", "csv=p=0", path,
                capture_output=True, text=True).stdout.strip()
    return float(seconds), bool(sound)


def main(argv=None):
    ap = argparse.ArgumentParser(description="Cut the server's trailer from a recording.")
    ap.add_argument("recording")
    ap.add_argument("out")
    ap.add_argument("--start", type=float, default=0.0, help="where the trailer begins in the recording (s)")
    ap.add_argument("--freeze", type=float, required=True, help="the moment that stands still (s, in the recording)")
    ap.add_argument("--slow", type=float, default=5.0, help="how long the slowdown takes (s)")
    ap.add_argument("--rewind", type=float, default=8.0, help="how long the way back takes (s)")
    ap.add_argument("--logo", default=LOGO)
    ap.add_argument("--size", default="1920x1080")
    ap.add_argument("--fps", default="60")
    args = ap.parse_args(argv)

    seconds, has_sound = probe(args.recording)
    length = args.freeze - args.start
    if args.start < 0 or args.freeze > seconds or not math.isfinite(length):
        ap.error("--start and --freeze must lie in the recording (%.1f s)" % seconds)
    if args.slow <= 0 or args.rewind <= END_FADE or length <= args.slow / 2:
        ap.error("the trailer is too short for this slowdown, or --slow / --rewind too small")
    size = tuple(int(n) for n in args.size.split("x"))
    part = ["-ss", "%.3f" % args.start, "-t", "%.3f" % length, "-i", args.recording]

    with tempfile.TemporaryDirectory() as tmp:
        samples = array.array("h")
        if has_sound:
            samples.frombytes(run("ffmpeg", "-v", "error", *part, "-vn", "-f", "s16le", "-ac", str(CHANNELS), "-ar", str(RATE),
                                  "-", capture_output=True).stdout)
        track = os.path.join(tmp, "sound.raw")
        with open(track, "wb") as fh:
            soundtrack(samples, length, args.slow, args.rewind).tofile(fh)
        run("ffmpeg", "-v", "error", "-stats", "-y", *part,
            "-loop", "1", "-framerate", args.fps, "-t", str(LOGO_TIME), "-i", args.logo,
            "-f", "s16le", "-ac", str(CHANNELS), "-ar", str(RATE), "-i", track,
            "-filter_complex", video_filter(length, args.slow, args.rewind, size, args.fps),
            "-map", "[v]", "-map", "2:a", "-c:v", "libx264", "-preset", "medium", "-crf", "18", "-c:a", "aac", "-b:a", "192k",
            "-movflags", "+faststart", args.out)
    print("%s: %.1f s" % (args.out, timeline(length, args.slow, args.rewind)["end"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
