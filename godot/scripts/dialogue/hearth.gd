extends Node2D
var t=0.0
var wait=0.0
func _process(delta):
    wait+=delta
    if wait<0.05: return
    t+=wait
    wait=0.0
    queue_redraw()
func _draw():
    var gust=sin(t*1.3)*0.55+sin(t*0.7)*0.4
    var intensity=0.7+0.12*sin(t*9.1)+0.18*sin(t*4.1)
    var source=get_parent().texture
    if source==null: return
    for pos in [Vector2(361,20),Vector2(558,6),Vector2(212,40)]:
        for j in 12:
            var shift=roundi(sin(j*PI/12)*sin(t*2.3+pos.x)*1.25)
            if shift:
                var q=Rect2(pos+Vector2(0,3*j),Vector2(40,3))
                draw_texture_rect_region(source,Rect2(q.position+Vector2(shift,0),q.size),q)
    for i in 10:
        draw_circle(Vector2(640,369),12+6*i,Color(1,0.5,0.16,0.019*intensity))
    for i in 7:
        var p=Vector2(621+6*i,370+3*sin(i))
        var lift=6+4*sin(t*8+i)+3*sin(t*12+i*2)
        draw_line(p,p+Vector2(2*gust+sin(t*6+i),-lift),Color(1,0.73,0.34,0.45),2.5,true)
        var f=fposmod(t*0.35+i/7.0,1)
        draw_circle(Vector2(641+f*18*gust,273-95*f),6+11*f,Color(0.96,0.93,0.87,0.038*(1-f)))
        if f<0.4: draw_circle(p+Vector2(gust*26*f,-f*110),1.3,Color(1,0.77,0.28,0.82-2*f))
