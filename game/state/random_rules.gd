## 按 FA9D–FAD4 推进随机数。AC 到 AF 依次放在 32 位状态的低字节到高字节。
## 四个字节的循环右移要传递进位，随后分别加 5、7、11、13。
class_name RandomRules
extends RefCounted


## 读档从新的 32 位随机序列开始。排除零值、存档种子和读档前正在使用的种子。
static func seed_after_load(saved: int, current: int) -> int:
	var fresh := randi()
	while fresh == 0 or fresh == (saved & 0xFFFFFFFF) or fresh == (current & 0xFFFFFFFF):
		fresh = randi()
	return fresh - 0x100000000 if fresh >= 0x80000000 else fresh


static func advance(packed_state: int) -> Array:
	var value: int = packed_state & 0xFFFFFFFF
	var a: int = value & 255
	var b: int = (value >> 8) & 255
	var c: int = (value >> 16) & 255
	var d: int = value >> 24
	var carry: int = 1 if ((a ^ b) & 2) != 0 else 0
	var next_carry: int = a & 1
	a = (a >> 1) | (carry << 7)
	carry = next_carry
	next_carry = b & 1
	b = (b >> 1) | (carry << 7)
	carry = next_carry
	next_carry = c & 1
	c = (c >> 1) | (carry << 7)
	carry = next_carry
	d = (d >> 1) | (carry << 7)
	# Each ADC is preceded by CLC; addition does not propagate.
	a = (a + 5) & 255
	b = (b + 7) & 255
	c = (c + 11) & 255
	d = (d + 13) & 255
	var packed: int = a | (b << 8) | (c << 16) | (d << 24)
	if packed >= 0x80000000:
		packed -= 0x100000000  # unchecked((int)(uint)) 的 int32 符号回绕
	return [a, packed]
