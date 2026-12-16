"""Identical, generated library for the loopback SMB, NFS and WebDAV checks."""
import shutil


def seed(media):
    videos = media / "Café & 夜 #1 + 50%"
    shows = media / "Shows"
    videos.mkdir(parents=True)
    shows.mkdir()
    stem = "Test & 演奏 + 100%"
    shutil.copyfile(".local/media/movie.mp4", videos / (stem + ".mp4"))
    shutil.copyfile(".local/media/episode.mkv", shows / "Signal.S02E03.mkv")
    (videos / (stem + ".nfo")).write_text("<movie><title>Test Film</title></movie>")
    (videos / (stem + ".en.srt")).write_text("1\n00:00:01,000 --> 00:00:17,000\nHello\n\n")
