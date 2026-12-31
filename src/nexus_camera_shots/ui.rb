require 'sketchup.rb'

module NexusCameraShots
  # ------------------------------------------------------------------
  # Native UI. No embedded browser: every dialog is UI.inputbox, which
  # renders as an ordinary platform dialog and behaves identically on
  # Windows and macOS across every SketchUp version.
  # ------------------------------------------------------------------
  module UI_

    @in_lens = false
    @saved   = nil

    def self.in_lens?; @in_lens; end

    # ---------------- helpers ----------------

    def self.model; Sketchup.active_model; end

    def self.need_rig
      st = Rig.state(model)
      unless st
        ::UI.messagebox("No camera yet.\n\nSelect an object and use Create Camera first.")
        return nil
      end
      st
    end

    def self.fmt(v, dp = 0)
      dp.zero? ? v.round.to_s : format("%.#{dp}f", v)
    end

    # Pixels of on-screen movement per frame at 30 fps. Under 8 reads as
    # smooth; over 14 is where viewers start to lose the subject.
    def self.pace(arc, count, seconds, fov)
      total = count * seconds
      return [0.0, 0.0] if total <= 0 || fov <= 0
      deg_s = arc.abs / total
      [deg_s, (deg_s / fov) * 1920.0 / 30.0]
    end

    def self.verdict(px)
      return 'smooth'                     if px <= 8.0
      return 'a little quick'             if px <= 14.0
      'TOO FAST - add scenes or seconds'
    end

    # ---------------- create ----------------

    def self.create
      m = model
      res = ::UI.inputbox(['Camera type'],
                          ['Orbit around an object (looks inward)'],
                          ['Orbit around an object (looks inward)|' \
                           'Stand in the middle and pan (looks outward)'],
                          'Nexus Camera - Create')
      return unless res
      outward = res[0].start_with?('Stand')

      centre, size, whole = Shots.target_from_selection(m)
      if size.to_f < 1.0
        ::UI.messagebox('That selection has no size. Select an object first.')
        return
      end

      if outward
        distance, eyeh, elev = size.to_f * 1.2, size.to_f * 0.25, -12.0
      else
        distance, eyeh, elev = size.to_f * 2.5, 0.0, 25.0
      end

      m.start_operation('Create camera', true)
      Rig.build(m, [centre.x.to_f, centre.y.to_f, centre.z.to_f],
                distance, elev, 0.0, 0.0, 45.0, size.to_f, outward, eyeh)
      m.commit_operation
      m.active_view.invalidate

      where = outward ? 'standing at the centre, looking outward' :
                        (whole ? 'around the whole model' : 'around your selection')
      Sketchup.status_text = "Camera created #{where}. Use Adjust Camera to frame the shot."
    end

    # ---------------- adjust ----------------

    def self.adjust
      st = need_rig or return
      out = st['outward']

      prompts  = [ out ? 'Facing (degrees)' : 'Orbit angle (degrees)',
                   out ? 'Pitch (negative looks down)' : 'Elevation (degrees)',
                   out ? 'Preview distance' : 'Distance from object',
                   'Tilt (degrees)',
                   'Field of view (degrees)' ]
      defaults = [ fmt(st['angle']), fmt(st['elev']), fmt(st['distance']),
                   fmt(st['tilt']),  fmt(st['fov']) ]
      if out
        prompts  << 'Camera height above centre'
        defaults << fmt(st['eyeh'])
      end

      res = ::UI.inputbox(prompts, defaults, 'Nexus Camera - Adjust')
      return unless res

      angle = res[0].to_f
      elev  = res[1].to_f
      dist  = res[2].to_f
      tilt  = res[3].to_f
      fov   = res[4].to_f
      eyeh  = out ? res[5].to_f : st['eyeh']

      dist = 1.0  if dist <= 0
      fov  = 45.0 if fov <= 5 || fov >= 120

      m = model
      m.start_operation('Adjust camera', true)
      Rig.build(m, st['target'], dist, elev, angle, tilt, fov, st['size'], out, eyeh)
      m.commit_operation

      # If the user is looking through the lens, follow the change immediately.
      # (Rig.build no longer re-shows the rig tag, so the view stays clean.)
      if @in_lens
        target = Geom::Point3d.new(*st['target'])
        m.active_view.camera = Rig.camera_for(target, dist, elev, angle, tilt, fov, out, eyeh)
      end
      m.active_view.invalidate
      Sketchup.status_text = @in_lens ? 'Lens view updated.' : 'Camera updated.'
    end

    # ---------------- lens / overview ----------------

    def self.lens
      st = need_rig or return
      m = model
      @saved = Rig.snapshot(m.active_view) unless @in_lens
      Rig.tag_visible = false
      target = Geom::Point3d.new(*st['target'])
      m.active_view.camera = Rig.camera_for(target, st['distance'], st['elev'],
                                            st['angle'], st['tilt'], st['fov'],
                                            st['outward'], st['eyeh'])
      @in_lens = true
      Sketchup.status_text = 'Lens view. The panel sliders now update this view live.'
    end

    def self.overview
      m = model
      Rig.tag_visible = true
      Rig.restore(m.active_view, @saved) if @saved
      @saved = nil
      @in_lens = false
      m.active_view.invalidate
      Sketchup.status_text = 'Back to overview.'
    end

    # ---------------- A -> B ----------------

    def self.mark_end
      st = need_rig or return
      if Rig.mark_end(model)
        ::UI.messagebox("End position B saved.\n\n" \
          "Now move the camera to where the shot should START, then " \
          "Generate Scenes and choose 'A to B'.")
      end
    end

    def self.clear_end
      Rig.clear_end(model)
      Sketchup.status_text = 'End position B cleared.'
    end

    def self.goto_end
      st = need_rig or return
      unless st['end']
        ::UI.messagebox('No end position saved yet.')
        return
      end
      b = st['end']
      m = model
      m.start_operation('Go to end position', true)
      Rig.build(m, st['target'], b['distance'], b['elev'], b['angle'],
                b['tilt'], b['fov'], st['size'], st['outward'], b['eyeh'])
      m.commit_operation
      if @in_lens
        target = Geom::Point3d.new(*st['target'])
        m.active_view.camera = Rig.camera_for(target, b['distance'], b['elev'],
                                              b['angle'], b['tilt'], b['fov'],
                                              st['outward'], b['eyeh'])
      end
      m.active_view.invalidate
      Sketchup.status_text = 'Camera moved to end position B.'
    end

    # ---------------- generate ----------------

    MOVES = {
      'Smooth orbit'              => 'orbit',
      'Match cut (locked subject)'=> 'match',
      'A to B (fly between two saved positions)' => 'ab',
    }.freeze

    def self.generate
      st = need_rig or return

      res = ::UI.inputbox(
        ['Movement', 'Arc / pan (degrees)', 'Number of scenes',
         'Seconds per scene', 'Scene name prefix'],
        ['Smooth orbit', '90', '40', '0.5', 'Shot'],
        [MOVES.keys.join('|'), '', '', '', ''],
        'Nexus Camera - Generate Scenes')
      return unless res

      mode    = MOVES[res[0]] || 'orbit'
      arc     = res[1].to_f
      count   = res[2].to_i
      seconds = res[3].to_f
      prefix  = res[4].to_s.strip
      prefix  = 'Shot' if prefix.empty?

      if mode == 'ab' && st['end'].nil?
        ::UI.messagebox("A to B needs an end position.\n\n" \
          "Frame the end of the move, use 'Set End Position (B)', " \
          "then come back here.")
        return
      end

      # In A to B the turn comes from the difference between A and B, so the
      # arc field is not used.
      arc = 0.0 if mode == 'ab'

      deg_s, px = pace(mode == 'ab' ? 90.0 : arc, count, seconds, st['fov'])
      if px > 14.0 && mode != 'match'
        ok = ::UI.messagebox(
          "This will move about #{fmt(px)} pixels per frame at 30 fps.\n\n" \
          "Anything over 14 is hard to watch. Add scenes or seconds per scene " \
          "to slow it down.\n\nGenerate anyway?", MB_YESNO)
        return unless ok == IDYES
      end

      n = Shots.generate(model, st, count, seconds, mode, prefix, arc)
      total = (n * seconds).round(1)

      msg = "Created #{n} scenes: #{prefix}_01 to #{prefix}_#{format('%02d', n)}\n" \
            "Total run time: about #{total} seconds.\n"
      msg += "Pace: #{fmt(deg_s,1)} deg/sec, about #{fmt(px)} px per frame (#{verdict(px)}).\n" unless mode == 'match'
      msg += "\nThe camera rig is hidden in every scene.\n\n" \
             "Next: File > Export > Animation > Video, set 1080p, and export."
      ::UI.messagebox(msg)
    end

    def self.add_still
      st = need_rig or return
      res = ::UI.inputbox(['Scene name prefix', 'Hold for (seconds)'],
                          ['Shot', '3.0'], 'Nexus Camera - Add Still Shot')
      return unless res
      name = Shots.add_single(model, st, res[0], res[1].to_f)
      Sketchup.status_text =
        "#{name} saved as a still. Transitions switched off so it cuts, not flies."
    end

    # ---------------- cleanup ----------------

    def self.delete_rig
      overview if @in_lens
      m = model
      m.start_operation('Delete camera', true)
      Rig.erase(m)
      m.commit_operation
      m.active_view.invalidate
      Sketchup.status_text = 'Camera deleted.'
    end

    def self.delete_scenes
      res = ::UI.inputbox(['Delete all scenes starting with'], ['Shot'],
                          'Nexus Camera - Delete Scenes')
      return unless res
      n = Shots.delete_prefix(model, res[0].to_s)
      ::UI.messagebox(n.zero? ? "No scenes found starting with \"#{res[0]}\"." :
                                "Deleted #{n} scenes.")
    end

    def self.drag
      need_rig or return
      model.select_tool(DragTool.new)
    end

    def self.about
      ::UI.messagebox(
        "Nexus Camera #{NexusCameraShots::VERSION}\n\n" \
        "Creates orbit, match-cut and A-to-B camera moves as SketchUp scenes, " \
        "ready to export as an animation.\n\n" \
        "Quick start:\n" \
        "1. Camera > Nexus Camera opens the panel\n" \
        "2. Select an object, then Create Camera\n" \
        "3. Drag the sliders until the white guide box frames the shot\n" \
        "4. Look Through Lens to confirm\n" \
        "5. Generate Scenes\n" \
        "6. File > Export > Animation > Video at 1080p")
    end

  end
end
