extends SceneTree

const State = preload("res://scripts/game_state.gd")
const Pay = preload("res://scripts/physical_payment.gd")
const OWNER := "created"
const RING := {"ironRing":1}
var checks := 0
var failures := 0
var receipts := 0


class SmallPrice extends "res://scripts/campaign_packing.gd":
    func unit_price_cp(trader: String,id: String,buying: bool) -> int:
        return 75 if id == "ironRing" else super.unit_price_cp(trader,id,buying)

    func mass_of(id: String) -> int:
        return 1 if id == "test.grain" else super.mass_of(id)


func verify(ok: bool, message: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        printerr("PAYMENT WRITER FAILED: ",message)


func _initialize() -> void:
    run.call_deferred()


func snapshot() -> Array:
    return [State.roster.snapshot(),State.market.traders.duplicate(true),State.market.protected_items.duplicate(true)]


func set_cash(record: Dictionary,g: int,s: int,c: int) -> void:
    record.gold = g
    record.silver = s
    record.copper = c


func run() -> void:
    State.start_new_game()
    var p = State.packing
    var m = State.market.traders
    var wallet = p.coins(OWNER)
    verify(Pay.counts(m.Bera)==[89,99,100] and Pay.counts(m.Daro)==[44,98,200] and Pay.counts(m.Iven)==[14,99,100],"fresh tills")
    verify(wallet=={"gold":0,"silver":0,"copper":0} and State.inventory.bags.is_empty(),"live profile starts empty")
    verify(State.market.traders.Bera.stock==State.market.PROFILES.Bera.stock and Pay.value(Pay.counts(m.Bera))==900000,"Bera stock and value")
    verify(Pay.value(Pay.counts(m.Daro))==450000 and Pay.value(Pay.counts(m.Iven))==150000,"Daro and Iven values")
    verify(p.unit_price_cp("Daro","shortbow",true)==410000,"round before scaling")
    set_cash(wallet,17,99,100)
    var q = p.quote("Daro",OWNER,RING,{})
    verify(q.error=="" and q.pay==[17,99,100] and q.change==[0,0,0],"mixed exact")
    q.pay[0] = 99
    verify(p.exchange("Daro",OWNER,RING,{},q.token)=="","caller cannot mutate bound quote")
    verify(Pay.counts(wallet)==[0,0,0] and Pay.counts(m.Daro)==[61,197,300],"both physical deltas")
    State.ensure_draft()
    verify(Pay.counts(m.Daro)==[61,197,300],"no refill")
    State.start_new_game()
    State.packing = SmallPrice.new()
    p = State.packing
    var till = State.market.traders.Daro
    wallet = p.coins(OWNER)
    var bags = State.inventory.bags
    set_cash(wallet,0,1,0)
    set_cash(till,0,0,24)
    bags.dagger = 65
    bags.sageRing = 4
    verify(p.carried_mass(OWNER)==20365,"initial mass")
    var base = snapshot()
    q = p.quote("Daro",OWNER,RING,{})
    verify(q.status=="NO_CHANGE" and q.token=="" and snapshot()==base,"missing change")
    till.copper = 25
    bags["test.grain"] = 1
    q = p.quote("Daro",OWNER,RING,{})
    verify(q.status=="OVERLOAD" and q.lightest_g==20501 and not q.error.is_empty(),"one gram excess")
    bags.erase("test.grain")
    q = p.quote("Daro",OWNER,RING,{})
    verify(q.error=="" and q.load_g==20500 and q.change==[0,0,25],"exact boundary")
    set_cash(till,0,1,25)
    q = p.quote("Daro",OWNER,RING,{})
    set_cash(till,0,0,125)
    base = snapshot()
    verify(p.exchange("Daro",OWNER,RING,{},q.token)!="" and snapshot()==base,"equal-value stale till")
    q = p.quote("Daro",OWNER,RING,{})
    State.ensure_draft()
    verify(p.exchange("Daro",OWNER,RING,{},q.token)!="" and snapshot()==base,"settings invalidation")
    q = p.quote("Daro",OWNER,RING,{})
    p.trade_completed.connect(func(_trader,_owner): receipts += 1)
    verify(p.exchange("Daro",OWNER,RING,{},q.token)=="" and receipts==1,"one receipt")
    verify(p.exchange("Daro",OWNER,RING,{},q.token)!="" and receipts==1,"no replay")
    verify(p.carried_mass(OWNER)==20500 and Pay.counts(wallet)==[0,0,25],"return change weighed")
    q = p.quote("Daro",OWNER,{},RING)
    verify(q.payer=="merchant" and q.pay==[0,1,0] and q.change==[0,0,25],"skip overweight exact payout")
    bags.dagger -= 2
    q = p.quote("Daro",OWNER,{},RING)
    verify(q.payer=="merchant" and q.pay==[0,0,75],"merchant exact sale")
    bags.dagger += 2
    set_cash(till,0,1,0)
    q = p.quote("Daro",OWNER,{},RING)
    verify(q.pay==[0,1,0] and q.change==[0,0,25],"reverse change")
    verify(p.exchange("Daro",OWNER,{},RING,q.token)=="" and Pay.counts(wallet)==[0,1,0],"reverse commit")
    bags.dagger = 70
    q = p.quote("Daro",OWNER,{},{"dagger":1})
    verify(q.status=="MERCHANT_SHORT","unfunded merchant")
    till.gold = 4
    base = snapshot()
    q = p.quote("Daro",OWNER,{},{"dagger":1})
    verify(q.status=="OVERLOAD" and snapshot()==base,"no exception for lighter sale")
    bags.dagger = 1
    q = p.quote("Daro",OWNER,{},{"dagger":1})
    till.stock.make_read_only()
    base = snapshot()
    verify(p.exchange("Daro",OWNER,{},{"dagger":1},q.token)!="" and snapshot()==base,"preflight locked stock")
    var exact = Pay.plan([1,100,0],[0,0,0],10000,0,20500,15,20500)
    verify(exact.status=="OK" and exact.pay==[0,100,0],"capacity before coin count")
    var payout = Pay.plan([0,0,0],[14,99,100],0,150000,1500,-750,20500)
    verify(payout.pay==[14,99,100] and payout.after_g==1815,"full Iven till")
    var swap = Pay.plan([0,100,0],[2,0,0],0,10000,20500,0,20500)
    verify(swap.status=="OVERLOAD","no disguised swap")
    verify(Pay.plan([0,0.5,0],[0,0,0],1,0,0,0,50).status=="INVALID","fractional coins")
    await check_screen()
    if failures == 0:
        print("PAYMENT WRITER PASSED: %d checks" % checks)
    quit(1 if failures else 0)


func check_screen() -> void:
    State.start_new_game()
    State.packing = SmallPrice.new()
    var p = State.packing
    set_cash(p.coins(OWNER),0,1,0)
    set_cash(State.market.traders.Daro,0,0,25)
    var screen = load("res://scripts/trade_screen.gd").new()
    root.add_child(screen)
    screen.configure("Daro",OWNER)
    screen._adjust(true,"ironRing",1)
    await process_frame
    verify(screen.status.text.contains("25 C") and screen.totals.text.contains("75 copper"),"physical confirmation")
    var token = screen._token
    screen.leave()
    verify(p.exchange("Daro",OWNER,RING,{},token)!="","back cancels")
    screen.queue_free()
    await process_frame
