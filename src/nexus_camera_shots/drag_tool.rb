require 'sketchup.rb'

module NexusCameraShots
  # ------------------------------------------------------------------
  # Drag left/right to orbit, up/down to change height.
  # Hold Shift while dragging to change distance instead.
  # ------------------------------------------------------------------
  class DragTool

    CURSOR = 632 # rotate cursor

    def initialize
      @dragging = false
    end

    def activate
      @model = Sketchup.active_model
      @st = Rig.state(@model)
      unless @st
        UI.messagebox("Create a camera first, then drag it.")
        @model.select_tool(nil)
        return
      end
      Sketchup.status_text = 'Drag: left/right orbits, up/down changes height. Hold Shift for distance. Esc to finish.'
      @model.active_view.invalidate
    end

    def deactivate(view)
      Sketchup.status_text = ''
      view.invalidate
    end

    def onSetCursor
      UI.set_cursor(CURSOR)
    end

    def onLButtonDown(_flags, x, y, _view)
      @dragging = true
      @last = [x, y]
      @st = Rig.state(Sketchup.active_model) || @st
    end

    def onLButtonUp(_flags, _x, _y, _view)
      @dragging = false
      push_to_panel
    end

    def onMouseMove(flags, x, y, view)
      return unless @dragging && @st
      dx = x - @last[0]
      dy = y - @last[1]
      @last = [x, y]

      shift = (flags & 1) == 1 # COPY_MODIFIER_MASK / shift

      if shift
        @st['distance'] = [@st['distance'] + dx * (@st['size'] * 0.01), 1.0].max
      else
        @st['angle'] = (@st['angle'] + dx * 0.4) % 360.0
        @st['elev']  = Rig.clamp(@st['elev'] - dy * 0.35, -89.0, 89.0)
      end

      rebuild(view)
    end

    def onCancel(_reason, _view)
      Sketchup.active_model.select_tool(nil)
    end

    def onKeyDown(key, _rpt, _flags, _view)
      return unless @st
      step = 5.0
      case key
      when 37 then @st['angle'] = (@st['angle'] - step) % 360.0   # left
      when 39 then @st['angle'] = (@st['angle'] + step) % 360.0   # right
      when 38 then @st['elev'] = Rig.clamp(@st['elev'] + step, -89.0, 89.0)  # up
      when 40 then @st['elev'] = Rig.clamp(@st['elev'] - step, -89.0, 89.0)  # down
      else return
      end
      rebuild(Sketchup.active_model.active_view)
      push_to_panel
    end

    private

    def rebuild(view)
      model = Sketchup.active_model
      model.start_operation('Move camera', true, false, true)
      Rig.build(model, @st['target'], @st['distance'], @st['elev'],
                @st['angle'], @st['tilt'], @st['fov'], @st['size'],
                @st['outward'], @st['eyeh'])
      model.commit_operation
      view.invalidate
    end

    def push_to_panel
      return unless @st
      Sketchup.status_text = format('Facing %d deg  ·  elevation %d deg  ·  distance %d',
                                    @st['angle'].round, @st['elev'].round, @st['distance'].round)
    end

  end
end
