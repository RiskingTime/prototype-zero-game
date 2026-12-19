extends RefCounted

# [gold, silver, copper]. Signed flows are payer to payee. All arithmetic is
# integer. Reject malformed purses before multiplication or indexing.
const MAX_COINS := 100000000
const MAX_AMOUNT := 1000000000000
const NAMES := ["gold","silver","copper"]


static func counts(record: Dictionary) -> Array:
    return [record.get("gold"),record.get("silver"),record.get("copper")]


static func valid(wallet) -> bool:
    if not wallet is Array or wallet.size() != 3:
        return false
    for n in wallet:
        if not n is int or n < 0 or n > MAX_COINS:
            return false
    return true


static func value(w: Array) -> int:
    return w[0]*10000 + w[1]*100 + w[2]


static func number(w: Array) -> int:
    return w[0]+w[1]+w[2]


static func describe(w: Array) -> String:
    if not valid(w):
        return "Invalid purse"
    return "%d G / %d S / %d C" % w


@warning_ignore("integer_division")
static func _floor(n: int, d: int) -> int:
    return n / d if n >= 0 else - ((-n + d - 1) / d)


static func _ceil(n: int, d: int) -> int:
    return -_floor(-n,d)


static func _prefer(a: Array, b: Array) -> bool:
    for i in a.size():
        if a[i] != b[i]:
            return a[i] < b[i]
    return false


static func plan(carrier, merchant, cost, credit, before, goods_delta, limit) -> Dictionary:
    if before == null or goods_delta == null or limit == null:
        return {"status":"UNKNOWN_MASS"}
    var invalid := {"status":"INVALID"}
    if not valid(carrier) or not valid(merchant):
        return invalid
    for n in [cost,credit,before,limit]:
        if not n is int or n < 0 or n > MAX_AMOUNT:
            return invalid
    if not goods_delta is int or goods_delta < -MAX_AMOUNT or goods_delta > MAX_AMOUNT:
        return invalid
    var base: int = before - 5 * number(carrier)
    if base < 0 or base+goods_delta < 0 or (cost == 0 and credit == 0):
        return invalid
    var net: int = cost-credit
    var target := absi(net)
    var direction := 1 if net >= 0 else -1
    var a: Array = carrier if net >= 0 else merchant
    var b: Array = merchant if net >= 0 else carrier
    if value(a) < target:
        return {"status":"CARRIER_SHORT" if net > 0 else "MERCHANT_SHORT","missing_cp":target-value(a)}
    var best := {}
    var rank := []
    var lightest := -1
    var lo := maxi(0,_ceil(target-100*a[1]-a[2],10000))
    var hi := mini(a[0],_ceil(target,10000))
    for g in range(hi,lo-1,-1):
        var r := target-10000*g
        var low := maxi(-b[1],_ceil(r-a[2],100))
        var high := mini(a[1],_floor(r+b[2],100))
        if low > high:
            continue
        # Opposing silver and copper cannot exchange a whole silver.
        # Outside the exact interval only the two adjacent counts can
        # be legitimate change, plus negative silver paid back on gold.
        high = mini(high,maxi(0,_ceil(r,100)))
        low = maxi(low,mini(0,_floor(r,100)))
        if g > 0:
            low = maxi(low,-99)
        var s := high
        while s >= low:
            var c := r-100*s
            var signed_count := g+s+c
            var after: int = before+goods_delta-5*direction*signed_count
            var current := s
            s -= 1
            if (current*c < 0 and absi(c) >= 100) or (g > 0 and 100*maxi(0,-current)+maxi(0,-c) >= 10000):
                continue
            lightest = after if lightest < 0 else mini(lightest,after)
            if after > limit:
                # Decreasing silver by one increases tender by 99 coins.
                if direction < 0:
                    break
                if current >= 0 and c >= 0:
                    s = maxi(low,current-_ceil(after-limit,495)) if current > low else low-1
                continue
            var pay := [g,maxi(current,0),maxi(c,0)]
            var change := [0,maxi(-current,0),maxi(-c,0)]
            var candidate := [value(change),number(pay)+number(change),-g,-pay[1],-pay[2],0,-change[1],-change[2]]
            if not rank.is_empty() and not _prefer(candidate,rank):
                continue
            var ca := []
            var ma := []
            for i in 3:
                var flow: int = direction*(pay[i]-change[i])
                ca.append(carrier[i]-flow)
                ma.append(merchant[i]+flow)
            if not valid(ca) or not valid(ma):
                continue
            rank = candidate
            best = {"status":"OK","net_cp":net,"payer":"carrier" if net>0 else ("merchant" if net<0 else "none"),
                "pay":pay,"change":change,"after_g":after,"carrier_after":ca,"merchant_after":ma}
            # Descending G then S minimizes the coins in an exact plan.
            if candidate[0] == 0:
                return best
    if not best.is_empty():
        return best
    if lightest < 0:
        return {"status":"NO_CHANGE"}
    return {"status":"OVERLOAD","lightest_g":lightest,"limit_g":limit}
