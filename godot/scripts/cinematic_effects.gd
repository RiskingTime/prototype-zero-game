extends Node2D
var effects := []
var seconds := 0.0
var flame: ImageTexture
var soft: GradientTexture2D

func _ready():
    soft = GradientTexture2D.new()
    soft.gradient = Gradient.new()
    soft.gradient.colors = PackedColorArray([Color.WHITE,Color(1,1,1,0)])
    soft.fill = GradientTexture2D.FILL_RADIAL
    soft.fill_from = Vector2(0.5,0.5)
    soft.fill_to = Vector2(1.0,0.5)

func halo(p: Vector2,r: float,c: Color):
    draw_texture_rect(soft,Rect2(p-Vector2.ONE*r,Vector2.ONE*r*2),false,c)

func _draw():
    var t := seconds
    for e in effects:
        var p := Vector2(e.x,e.y)
        match "MG09" if e.get("variant", "camp") == "MG09" else e.type:
            "light":
                var v := 0.54+0.22*sin(t*10+p.x)+0.16*sin(t*17)+0.08*sin(t*25)
                halo(p,e.radius,Color(1,0.51,0.11,v*e.strength))
            "chimney":
                draw_rect(Rect2(p+Vector2(-14,1),Vector2(29,49)),Color("26191c"))
                for j in 7:
                    var h := 10 if j%2 else 16
                    draw_rect(Rect2(p+Vector2(-13,5+6*j),Vector2(h,5)),Color("62463b"))
                    draw_rect(Rect2(p+Vector2(-12+h,5+6*j),Vector2(26-h,5)),Color("403136"))
                draw_rect(Rect2(p+Vector2(-17,0),Vector2(35,6)),Color("352329"))
                draw_rect(Rect2(p+Vector2(-17,0),Vector2(35,2)),Color("925f4b"))
            "smoke":
                for j in 52:
                    var u := fposmod(t*0.145+j*0.618034,1)
                    halo(p+Vector2(u*(e.wind+10*sin(9*u-t*1.2)+11*sin(j*5)),-u*e.rise),6+u*25,Color(0.73,0.67,0.67,0.095*(1-u)*minf(1,u*18)))
            "MG09":
                for j in 86:
                    var u := fposmod(t*0.084+j*0.618034,1)
                    var age := t-11.905*u
                    var amount := clampf((age+2)/7,0,1)*(0.78+0.14*sin(age*1.5)+0.08*cos(age*2.4))
                    var dx: float = e.wind*pow(u,1.58)+sin(2.7*u+t*0.57)*u*8+sin(13*u-t*0.8)*u*7+u*9*sin(j*5)
                    var dy: float = -e.rise*u+u*4*sin(j*3.4)
                    var radius := 3+u*24+u*4*cos(j*4.7)
                    halo(p+Vector2(dx,dy),radius,Color(0.894,0.835,0.757,0.135*amount*(1-pow(u,1.2))*minf(1,u*27)))
            "embers":
                for j in int(e.count):
                    var u := fposmod(t*0.4+j/e.count,1)
                    var offset := Vector2(sin(j*17)*e.count+u*e.wind+3*sin(7*t+j),-e.rise*u)
                    draw_rect(Rect2(p+offset,Vector2(2,3)),Color(1,0.62,0.15,1-u))
            "flame":
                if flame:
                    var size_px: Vector2 = Vector2.ONE*e.size
                    draw_texture_rect_region(flame,Rect2(p-size_px*Vector2(0.5,1),size_px),Rect2(64*(int(t*e.fps)%8),0,64,64))
