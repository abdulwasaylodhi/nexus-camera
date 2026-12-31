require 'sketchup.rb'

module NexusCameraShots
  # ------------------------------------------------------------------
  # The camera sits on a sphere around the target.
  #
  #   distance   true 3D distance from the object (controls object size)
  #   angle      azimuth: orbit around it, degrees
  #   elev       elevation: how high it sits, degrees (0 level, 90 overhead)
  #   tilt       aims the lens up/down WITHOUT moving the camera
  #
  # Elevation moves the camera and keeps the object the same size on screen.
  # Tilt only re-aims it, shifting the subject within the frame.
  # ------------------------------------------------------------------
  module Rig

    DICT     = 'NexusCameraRig'.freeze
    TAG_NAME = 'NEXUS Camera Rig'.freeze

    ASPECT   = 16.0 / 9.0
    DEG      = Math::PI / 180.0
    MAX_ELEV = 89.0
    MAX_TILT = 70.0

    def self.clamp(v, lo, hi)
      return lo if v < lo
      return hi if v > hi
      v
    end

    # ---------------- tag handling ----------------

    def self.tag(model)
      model.layers[TAG_NAME] || model.layers.add(TAG_NAME)
    end

    def self.tag_visible=(v)
      model = Sketchup.active_model
      t = tag(model)
      t.visible = v
    rescue StandardError
      nil
    end

    # ---------------- lookup ----------------

    def self.find(model)
      model.entities.grep(Sketchup::Group).find do |g|
        g.valid? && g.get_attribute(DICT, 'is_rig', false)
      end
    end

    def self.exists?(model)
      !find(model).nil?
    end

    def self.state(model)
      g = find(model)
      return nil unless g
      t = g.get_attribute(DICT, 'target')
      return nil unless t.is_a?(Array) && t.length == 3

      dist = g.get_attribute(DICT, 'distance', 100.0).to_f
      elev = g.get_attribute(DICT, 'elev', nil)

      if elev.nil?
        # Migrate a v2.0 rig, which stored horizontal distance + height.
        h    = g.get_attribute(DICT, 'height', 0.0).to_f
        r    = dist
        dist = Math.sqrt(r * r + h * h)
        elev = (r.abs < 1e-9 && h.abs < 1e-9) ? 30.0 : Math.atan2(h, r) / DEG
      end

      {
        'target'   => t,
        'distance' => dist.to_f,
        'elev'     => clamp(elev.to_f, -MAX_ELEV, MAX_ELEV),
        'angle'    => g.get_attribute(DICT, 'angle', 0.0).to_f,
        'tilt'     => clamp(g.get_attribute(DICT, 'tilt', 0.0).to_f, -MAX_TILT, MAX_TILT),
        'fov'      => g.get_attribute(DICT, 'fov', 45.0).to_f,
        'size'     => g.get_attribute(DICT, 'size', 100.0).to_f,
        'outward'  => g.get_attribute(DICT, 'outward', false) ? true : false,
        'eyeh'     => g.get_attribute(DICT, 'eyeh', 0.0).to_f,
        'end'      => end_state(g)
      }
    end

    # ---------------- A -> B endpoints ----------------
    # The rig remembers a second, complete camera position. Generate can then
    # fly from where the rig sits now (A) to that saved position (B).

    END_KEYS = %w[distance elev angle tilt fov eyeh].freeze

    def self.end_state(group)
      return nil unless group.get_attribute(DICT, 'has_end', false)
      h = {}
      END_KEYS.each { |k| h[k] = group.get_attribute(DICT, "end_#{k}", 0.0).to_f }
      h
    end

    def self.mark_end(model)
      g = find(model)
      return nil unless g
      st = state(model)
      return nil unless st
      END_KEYS.each { |k| g.set_attribute(DICT, "end_#{k}", st[k].to_f) }
      g.set_attribute(DICT, 'has_end', true)
      st
    end

    def self.clear_end(model)
      g = find(model)
      return false unless g
      g.set_attribute(DICT, 'has_end', false)
      true
    end

    # ---------------- maths ----------------

    # Position on the sphere. Distance is the true 3D radius, so changing
    # elevation does NOT change how large the object appears on screen.
    def self.eye_for(target, distance, elev_deg, az_deg)
      e = clamp(elev_deg.to_f, -MAX_ELEV, MAX_ELEV) * DEG
      a = az_deg.to_f * DEG
      h = distance * Math.cos(e)
      Geom::Point3d.new(
        target.x + h * Math.cos(a),
        target.y + h * Math.sin(a),
        target.z + distance * Math.sin(e)
      )
    end

    # Where the lens points once tilt is applied. Tilt never moves the camera.
    def self.aim_for(target, distance, elev_deg, az_deg, tilt_deg)
      t = clamp(tilt_deg.to_f, -MAX_TILT, MAX_TILT)
      return target if t.abs < 1e-9
      eye = eye_for(target, distance, elev_deg, az_deg)
      _d, _r, up = basis(eye, target)
      target.offset(up, distance * Math.tan(t * DEG))
    end

    # Outward rig: the camera STANDS at the target (raised by eye_height) and
    # looks away from it. Sweeping the azimuth pans on the spot instead of
    # orbiting. Pitch is elev + tilt, negative looking down over the city.
    # `dolly` travels the camera FORWARD along its own view axis, away from the
    # pivot. Without it a push in outward mode would do nothing at all, because
    # moving the aim point along the same ray leaves the image unchanged.
    def self.outward_pair(target, distance, elev_deg, az_deg, tilt_deg,
                          eye_height, dolly = 0.0)
      base = Geom::Point3d.new(target.x, target.y, target.z + eye_height.to_f)
      p    = clamp(elev_deg.to_f + tilt_deg.to_f, -MAX_ELEV, MAX_ELEV) * DEG
      a    = az_deg.to_f * DEG
      ux   = Math.cos(p) * Math.cos(a)
      uy   = Math.cos(p) * Math.sin(a)
      uz   = Math.sin(p)
      eye  = Geom::Point3d.new(base.x + ux * dolly,
                               base.y + uy * dolly,
                               base.z + uz * dolly)
      aim  = Geom::Point3d.new(eye.x + ux * distance,
                               eye.y + uy * distance,
                               eye.z + uz * distance)
      [eye, aim]
    end

    def self.eye_aim(target, distance, elev_deg, az_deg, tilt_deg,
                     outward = false, eye_height = 0.0, dolly = 0.0)
      if outward
        outward_pair(target, distance, elev_deg, az_deg, tilt_deg,
                     eye_height, dolly)
      else
        [eye_for(target, distance, elev_deg, az_deg),
         aim_for(target, distance, elev_deg, az_deg, tilt_deg)]
      end
    end

    def self.camera_for(target, distance, elev_deg, az_deg, tilt_deg, fov,
                        outward = false, eye_height = 0.0, dolly = 0.0)
      eye, aim = eye_aim(target, distance, elev_deg, az_deg, tilt_deg,
                         outward, eye_height, dolly)
      cam = Sketchup::Camera.new(eye, aim, Z_AXIS)
      cam.perspective = true
      cam.fov = fov
      cam
    end

    # Basis vectors for the camera at this position.
    def self.basis(eye, target)
      dir = (target - eye)
      dir.normalize!
      up_ref = dir.parallel?(Z_AXIS) ? Y_AXIS : Z_AXIS
      right = dir.cross(up_ref)
      right.normalize!
      up = right.cross(dir)
      up.normalize!
      [dir, right, up]
    end

    # ---------------- build ----------------

    def self.erase(model)
      g = find(model)
      g.erase! if g && g.valid?
    end

    # Rebuilds the rig geometry. Safe to call repeatedly.
    def self.build(model, target_arr, distance, elev, az, tilt, fov, size_hint,
                   outward = false, eye_height = 0.0)
      target = Geom::Point3d.new(*target_arr)
      elev   = clamp(elev.to_f, -MAX_ELEV, MAX_ELEV)
      tilt   = clamp(tilt.to_f, -MAX_TILT, MAX_TILT)

      eye, aim = eye_aim(target, distance, elev, az, tilt, outward, eye_height)

      # Axes of the tilted view. Right stays level so the horizon never rolls.
      dir = (aim - eye); dir.normalize!
      up_ref = dir.parallel?(Z_AXIS) ? Y_AXIS : Z_AXIS
      right = dir.cross(up_ref); right.normalize!
      up = right.cross(dir); up.normalize!

      # Every adjustment rebuilds the group from scratch, so a saved end
      # position has to be carried across or it would be wiped the moment the
      # camera moved.
      old      = find(model)
      prev_end = old ? end_state(old) : nil

      # Remember whether the rig is currently hidden. Forcing it visible here
      # is what used to blank the screen: adjusting a setting while looking
      # through the lens put the camera body back in front of the lens.
      existing_tag = model.layers[TAG_NAME]
      was_visible  = existing_tag ? existing_tag.visible? : true

      erase(model)

      group = model.active_entities.add_group
      group.name = 'NEXUS Camera Rig'
      g = group.entities

      body = size_hint * 0.06
      body = distance * 0.03 if body <= 0

      hw = body * 0.5
      back = [
        eye.offset(right,  hw).offset(up,  hw).offset(dir, -body),
        eye.offset(right, -hw).offset(up,  hw).offset(dir, -body),
        eye.offset(right, -hw).offset(up, -hw).offset(dir, -body),
        eye.offset(right,  hw).offset(up, -hw).offset(dir, -body)
      ]
      front = back.map { |p| p.offset(dir, body) }
      g.add_face(back)
      g.add_face(front)
      4.times { |i| j = (i + 1) % 4; g.add_face([back[i], back[j], front[j], front[i]]) }

      lens = g.add_circle(eye.offset(dir, body * 0.15), dir, body * 0.34, 16)
      lf = g.add_face(lens)
      lf.pushpull(body * 0.5) if lf && lf.valid?

      # Framing preview centred on the AIM point, so tilt is visible.
      reach  = Math.sqrt((aim.x - eye.x)**2 + (aim.y - eye.y)**2 + (aim.z - eye.z)**2)
      half_h = reach * Math.tan(fov * DEG / 2.0)
      half_w = half_h * ASPECT

      frame = [
        aim.offset(right,  half_w).offset(up,  half_h),
        aim.offset(right, -half_w).offset(up,  half_h),
        aim.offset(right, -half_w).offset(up, -half_h),
        aim.offset(right,  half_w).offset(up, -half_h)
      ]
      4.times do |i|
        g.add_line(frame[i], frame[(i + 1) % 4])
        g.add_line(eye, frame[i])
      end
      g.add_line(eye, aim)

      # Crosshair marks the subject (inward) or the pivot the camera turns on
      # (outward), so you can always see what the rig is referenced to.
      cross = size_hint * 0.05
      cross = distance * 0.02 if cross <= 0
      mark  = outward ? eye : target
      g.add_line(mark.offset(right,  cross), mark.offset(right, -cross))
      g.add_line(mark.offset(up,     cross), mark.offset(up,    -cross))
      g.add_line(mark.offset(dir,    cross), mark.offset(dir,   -cross))
      if outward
        # a short mast from the ground up to the camera so its height reads
        g.add_line(Geom::Point3d.new(target.x, target.y, target.z), eye)
      end

      group.set_attribute(DICT, 'is_rig',   true)
      group.set_attribute(DICT, 'target',   [target.x.to_f, target.y.to_f, target.z.to_f])
      group.set_attribute(DICT, 'distance', distance.to_f)
      group.set_attribute(DICT, 'elev',     elev.to_f)
      group.set_attribute(DICT, 'angle',    az.to_f)
      group.set_attribute(DICT, 'tilt',     tilt.to_f)
      group.set_attribute(DICT, 'fov',      fov.to_f)
      group.set_attribute(DICT, 'size',     size_hint.to_f)
      group.set_attribute(DICT, 'outward',  outward ? true : false)
      group.set_attribute(DICT, 'eyeh',     eye_height.to_f)

      if prev_end
        END_KEYS.each { |k| group.set_attribute(DICT, "end_#{k}", prev_end[k]) }
        group.set_attribute(DICT, 'has_end', true)
      end

      t = tag(model)
      t.visible = was_visible
      group.layer = t
      group
    end

    # ---------------- camera snapshots ----------------
    # view.camera returns a LIVE reference, so it must be copied by value
    # or it gets mutated the moment a new camera is set.

    def self.snapshot(view)
      c = view.camera
      {
        eye:    Geom::Point3d.new(c.eye.x, c.eye.y, c.eye.z),
        target: Geom::Point3d.new(c.target.x, c.target.y, c.target.z),
        up:     Geom::Vector3d.new(c.up.x, c.up.y, c.up.z),
        persp:  c.perspective?,
        fov:    (c.perspective? ? c.fov : nil),
        height: (c.perspective? ? nil : c.height)
      }
    rescue StandardError
      nil
    end

    def self.restore(view, snap)
      return false unless snap
      cam = Sketchup::Camera.new(snap[:eye], snap[:target], snap[:up])
      cam.perspective = snap[:persp]
      if snap[:persp]
        cam.fov = snap[:fov] if snap[:fov]
      else
        cam.height = snap[:height] if snap[:height]
      end
      view.camera = cam
      view.invalidate
      true
    rescue StandardError
      false
    end

    # ---------------- reading a manually moved rig ----------------
    # If the user drags the rig with the native Move tool, recover
    # distance / height / angle from where it ended up.
    def self.read_back(model)
      g = find(model)
      return nil unless g && g.valid?
      st = state(model)
      return nil unless st

      target = Geom::Point3d.new(*st['target'])
      orig   = eye_for(target, st['distance'], st['elev'], st['angle'])
      moved  = orig.transform(g.transformation)

      dx = moved.x - target.x
      dy = moved.y - target.y
      dz = moved.z - target.z

      flat = Math.sqrt(dx * dx + dy * dy)
      dist = Math.sqrt(flat * flat + dz * dz)
      return st if dist < 1e-6

      az = Math.atan2(dy, dx) / DEG
      az += 360.0 while az < 0
      elev = Math.atan2(dz, flat) / DEG

      st.merge('distance' => dist, 'angle' => az,
               'elev' => clamp(elev, -MAX_ELEV, MAX_ELEV))
    end

  end
end
