local H = dofile("modding/tests/osnir_harness.lua")
local P = package.loaded.path_db
local origin, direction = { x=300, y=100 }, { x=1, y=0 }
function P:nearest_nodes() return { { 1, 1, 60, 0 } } end
function P:node_pos(pi, spi, ni)
	return { x=origin.x+(ni-60)*5*direction.x, y=origin.y+(ni-60)*5*direction.y }
end
for _, fps in ipairs({30,60}) do
	for _, vector in ipairs({ {1,0}, {0,1}, {0.6,0.8}, {-0.6,0.8} }) do
		for _, facing in ipairs({false,true}) do
			local h=H.osnir_new(fps)
			direction.x,direction.y=vector[1],vector[2]
			h.render.sprites[1].flip_x=facing
			local moved=false
			H.tick(3,function()
				local dx,dy=h.pos.x-origin.x,h.pos.y-origin.y
				assert(math.abs(dx*direction.y-dy*direction.x)<0.00001,"movement crossed the road")
				assert(dx*dx+dy*dy <= 0.10001^2,"longitudinal movement exceeded the subpixel radius")
				if dx*dx+dy*dy>0.0001 then moved=true end
				assert(h.render.sprites[1].flip_x==facing,"automatic turn mirrored the sprite")
			end)
			assert(moved and #H.store.damage_queue>=5 and H.voices()==0,"fixed facing broke native damage or mute")
		end
	end
end
print("PASS: 16 native walking cases: horizontal/vertical/diagonal roads, both facings, 30/60 Hz; fixed sprite, normal damage and silent turns")
local h=H.osnir_new(60)
direction.x,direction.y=1,0
h.render.sprites[1].flip_x=false
H.tick(1)
H.move(200,100)
H.tick(0.2)
assert(h.render.sprites[1].flip_x==true,"manual left move kept automatic facing")
H.tick(1)
assert(H.voices()==1)
H.enemy.pos.x=215
H.tick(1,function() assert(h.render.sprites[1].flip_x==true) end)
assert(H.M.osnir_states[h].facing==true,"new manual destination did not adopt new facing")
H.M:toggle_osnir()
H.move(300,100)
H.tick(0.2)
assert(h.render.sprites[1].flip_x==false,"disabled control still locked facing")
print("PASS: manual direction and disable restore native facing; new auto interval inherits manual facing")
