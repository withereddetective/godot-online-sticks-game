from PIL import Image

images = ["opponent_four.png", "opponent_one.png", "opponent_zero.png", "opponent_two.png", "opponent_three.png", "self_four.png", "self_three.png", "self_two.png", "self_one.png", "self_zero.png", ]
for i in images:
    img = Image.open(i).convert("RGBA")
    pixels = img.getdata()

    new_pixels = [
        (255, 255, 255, 0) if item[0] > 240 and item[1] > 240 and item[2] > 240 else item
        for item in pixels
    ]

    img.putdata(new_pixels)
    img.save(i[:-4]+"_fixed.png", "PNG")
