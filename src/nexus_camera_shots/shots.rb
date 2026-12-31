require 'sketchup.rb'

module NexusCameraShots
  module Shots

    # ---------------- selection sizing ----------------

    def self.target_from_selection(model)
      sel = model.selection
      if sel.empty?
        bb = model.bounds
        return [bb.center, bb.diagonal, true]
      end
      bb = Geom::BoundingBox.new
      sel.each { |e| bb.add(e.bounds) }
      centre = bb.center.transform(model.edit_transform)
      size   = bb.diagonal * model.edit_transform.xscale
      [centre, size, false]
    end

    # ---------------- helpers ----------------

    # Hide the rig tag and make sure scenes remember it as hidden.
    def self.with_rig_hidden(model)
      tag = Rig.tag(model)
      was = tag.visible?
      tag.visible = false
      yield
    ensure
      tag.visible = was if tag && !tag.deleted?
    end

    def self.apply_timing(page, mode, seconds)
      if mode == 'match'
        page.transition_time = 0
        page.delay_time      = seconds
      else
        page.transition_time = seconds
        page.delay_time      = 0
      end
    rescue StandardError
      nil
    end

    def self.set_global_timing(model, mode, seconds)
      hard = (mode == 'match')
      opts = model.options['PageOptions']
      # Turning transitions off entirely is the only reliable way to stop
      # SketchUp flying between scenes. A per-scene time of zero can still be
      # overridden by the model's own animation settings.
      opts['ShowTransition'] = !hard
      opts['TransitionTime'] = hard ? 0.0 : seconds
      opts['SlideTime']      = hard ? seconds : 0.0
    rescue StandardError
      nil
    end

    def self.next_index(model, prefix)
      taken = model.pages.map(&:name).grep(/\A#{Regexp.escape(prefix)}_(\d+)\z/) { $1.to_i }
      (taken.max || 0) + 1
    end

    # ---------------- single shot from current rig ----------------

    def self.add_single(model, st, prefix = 'Shot', seconds = 3.0)
      prefix  = 'Shot' if prefix.to_s.strip.empty?
      seconds = 3.0 if seconds.to_f <= 0
      view    = model.active_view
      target  = Geom::Point3d.new(*st['target'])
      name    = format('%s_%02d', prefix, next_index(model, prefix))

      # Every single shot is a hard cut, so lock the model's animation settings
      # to match. Otherwise SketchUp flies between them on export.
      set_global_timing(model, 'match', seconds.to_f)

      with_rig_hidden(model) do
        model.start_operation('Add shot', true)
        saved = Rig.snapshot(view)
        view.camera = Rig.camera_for(target, st['distance'], st['elev'],
                                     st['angle'], st['tilt'], st['fov'],
                                     st['outward'], st['eyeh'])
        page = model.pages.add(name)
        apply_timing(page, 'match', seconds.to_f)
        Rig.restore(view, saved)
        model.commit_operation
      end
      name
    end

    # ---------------- full sequence ----------------

    def self.generate(model, st, count, seconds, mode, prefix, arc = 360.0)
      count   = 2 if count < 2
      count   = 240 if count > 240
      seconds = 0.1 if seconds <= 0
      prefix  = 'Shot' if prefix.strip.empty?
      arc     = arc.to_f
      arc     = 360.0 if arc.abs > 360.0

      target = Geom::Point3d.new(*st['target'])
      view   = model.active_view
      saved  = Rig.snapshot(view)

      set_global_timing(model, mode, seconds)

      with_rig_hidden(model) do
        model.start_operation('Generate camera scenes', true)
        count.times do |i|
          # A full 360 stops one step short so it loops; anything else runs
          # right to the end position.
          frac  = (arc.abs >= 359.999) ? i.to_f / count : i.to_f / (count - 1)
          angle = st['angle'] + arc * frac

          # Eased progress for push/zoom so the move starts and ends gently
          # instead of snapping into motion.
          sm = frac * frac * (3.0 - 2.0 * frac)

          dist  = st['distance']
          fov   = st['fov']
          dolly = 0.0
          eyeh  = st['eyeh']

          if mode == 'ab' && st['end']
            b = st['end']
            # Distance and field of view move geometrically, not linearly. A
            # linear zoom spends most of its running time at the far end and
            # feels like it stalls; a constant rate of scale change does not.
            d0 = [st['distance'].to_f, 0.001].max
            d1 = [b['distance'].to_f,  0.001].max
            dist = d0 * ((d1 / d0)**sm)

            t0 = Math.tan(st['fov'] * Math::PI / 360.0)
            t1 = Math.tan(b['fov']  * Math::PI / 360.0)
            fov = 2.0 * Math.atan(t0 * ((t1 / t0)**sm)) * 180.0 / Math::PI
            fov = 5.0   if fov < 5.0
            fov = 110.0 if fov > 110.0

            # Angles take the shortest way round, so A=350 to B=10 turns 20
            # degrees forward rather than 340 degrees backward.
            da = ((b['angle'].to_f - st['angle'].to_f + 540.0) % 360.0) - 180.0
            angle = st['angle'] + da * sm

            eyeh = st['eyeh'] + (b['eyeh'].to_f - st['eyeh'].to_f) * sm
          end

          e = if mode == 'ab' && st['end']
                Rig.clamp(st['elev'] + (st['end']['elev'] - st['elev']) * sm, -89.0, 89.0)
              else
                st['elev']
              end
          ti = if mode == 'ab' && st['end']
                 st['tilt'] + (st['end']['tilt'] - st['tilt']) * sm
               else
                 st['tilt']
               end
          view.camera = Rig.camera_for(target, dist, e, angle,
                                       ti, fov,
                                       st['outward'], eyeh, dolly)
          page = model.pages.add(format('%s_%02d', prefix, i + 1))
          apply_timing(page, mode, seconds)
        end
        Rig.restore(view, saved)
        model.commit_operation
      end

      view.invalidate
      count
    end

    # ---------------- cleanup ----------------

    def self.delete_prefix(model, prefix)
      return 0 if prefix.strip.empty?
      doomed = model.pages.select { |p| p.name.start_with?(prefix) }
      return 0 if doomed.empty?
      model.start_operation('Delete scenes', true)
      doomed.each { |p| model.pages.erase(p) }
      model.commit_operation
      doomed.length
    end

  end
end
