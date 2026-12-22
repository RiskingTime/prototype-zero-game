extends SceneTree
const Film = preload("res://scripts/cinematic.gd")
var checks := 0
var failures := 0
var advances := 0
var callbacks := 0

func check(ok: bool, label: String):
    checks += 1
    if not ok:
        printerr("FAILED ",label)
        failures += 1

func _initialize():
    run.call_deferred()

func run():
    var paths := {Film.INTRO:180.0,Film.FOUND:104.0,"res://assets/cinematics/MG09.pzpack":55.5}
    for path in paths:
        var prev := advances
        Film.play(self,path,"res://scenes/opening_screen.tscn","Check",func(): callbacks+=1; return true)
        await scene_changed
        var movie = current_scene
        movie.advance.connect(func(target): advances+=1; check(target=="res://scenes/opening_screen.tscn","destination"))
        movie.set_process(false)
        check(movie.film_path==path and movie.pack.duration==paths[path],"identity and duration")
        check(movie.notice.visible and movie.notice.text.contains(path.get_file().get_basename()),"label")
        check(movie.film.texture==null and movie.audio.stream==null and movie.pack.frames.is_empty(),"no media")
        movie._process(0.3)
        movie.toggle_pause()
        var t = movie.elapsed
        movie._process(8.0)
        check(movie.paused and movie.elapsed==t,"pause")
        movie.toggle_pause()
        movie._process(paths[path]-movie.elapsed-0.05)
        check(not movie.is_leaving(),"no early advance")
        movie._process(0.06)
        check(movie.is_leaving(),"finish")
        movie.skip()
        await scene_changed
        check(advances==prev+1 and callbacks==advances,"one successor")
    if failures == 0:
        print("PLACEHOLDER TIMING PASSED: ",checks)
    quit(int(failures>0))
