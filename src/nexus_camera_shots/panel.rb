require 'sketchup.rb'

module NexusCameraShots
  # ------------------------------------------------------------------
  # The persistent panel. UI::HtmlDialog is the only way SketchUp offers
  # a modeless window that stays open, so it is what Profile Builder and
  # every comparable extension uses. The styling below follows SketchUp's
  # own dialog conventions so it reads as part of the application rather
  # than a web page.
  # ------------------------------------------------------------------
  module Panel

    @dlg = nil

    def self.visible?
      !@dlg.nil? && @dlg.visible?
    end

    def self.show
      if visible?
        @dlg.bring_to_front
        return
      end
      @dlg = ::UI::HtmlDialog.new(
        dialog_title:    'Nexus Camera',
        preferences_key: 'com.nexuscamera.panel.v32',
        scrollable:      true,
        resizable:       true,
        width:           320,
        height:          640,
        min_width:       290,
        min_height:      400,
        style:           ::UI::HtmlDialog::STYLE_UTILITY
      )
      @dlg.set_html(html)
      wire(@dlg)
      @dlg.set_on_closed { UI_.overview if UI_.in_lens?; @dlg = nil }
      @dlg.show
      # The page tells us when it has loaded; pushing state before that point
      # silently does nothing and would leave the panel stuck in its no-camera
      # state with no way back.
    end

    def self.close
      @dlg.close if visible?
      @dlg = nil
    end

    # Push the rig's current state into the panel's fields.
    def self.refresh
      return unless visible?
      st = Rig.state(Sketchup.active_model)
      if st.nil?
        @dlg.execute_script("setNoRig();")
        return
      end
      json = '{' \
        "\"angle\":#{st['angle'].round(1)}," \
        "\"elev\":#{st['elev'].round(1)}," \
        "\"distance\":#{st['distance'].round(1)}," \
        "\"tilt\":#{st['tilt'].round(1)}," \
        "\"fov\":#{st['fov'].round(1)}," \
        "\"eyeh\":#{st['eyeh'].round(1)}," \
        "\"outward\":#{st['outward']}," \
        "\"hasEnd\":#{st['end'] ? true : false}," \
        "\"lens\":#{UI_.in_lens?}" \
      '}'
      @dlg.execute_script("setState(#{json});")
    rescue StandardError
      nil
    end

    def self.status(text)
      return unless visible?
      @dlg.execute_script("setStatus(#{text.inspect});")
    rescue StandardError
      nil
    end

    # ----------------------------------------------------------------

    def self.wire(dlg)
      dlg.add_action_callback('ready') { |_c, _p| refresh }

      dlg.add_action_callback('create') do |_c, params|
        outward = params.to_s == 'out'
        m = Sketchup.active_model
        centre, size, whole = Shots.target_from_selection(m)
        if size.to_f < 1.0
          status('That selection has no size. Select an object first.')
          next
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
        refresh
        status(outward ? 'Camera placed at the centre, looking outward.' :
               (whole ? 'Camera created around the whole model.' :
                        'Camera created around your selection.'))
      end

      dlg.add_action_callback('update') do |_c, p|
        st = Rig.state(Sketchup.active_model)
        next unless st
        d  = p['distance'].to_f
        el = p['elev'].to_f
        a  = p['angle'].to_f
        ti = p['tilt'].to_f
        f  = p['fov'].to_f
        eh = p['eyeh'] ? p['eyeh'].to_f : st['eyeh']
        d = 1.0 if d <= 0
        f = 45.0 if f <= 5 || f >= 120
        m = Sketchup.active_model
        m.start_operation('Adjust camera', true, false, true)
        Rig.build(m, st['target'], d, el, a, ti, f, st['size'], st['outward'], eh)
        m.commit_operation
        # Follow the change live when looking through the lens. Rig.build
        # keeps the rig hidden, so the view stays clear.
        if UI_.in_lens?
          t = Geom::Point3d.new(*st['target'])
          m.active_view.camera = Rig.camera_for(t, d, el, a, ti, f, st['outward'], eh)
        end
        m.active_view.invalidate
      end

      dlg.add_action_callback('lens')     { |_c, _p| UI_.lens;     refresh }
      dlg.add_action_callback('overview') { |_c, _p| UI_.overview; refresh }
      dlg.add_action_callback('drag')     { |_c, _p| UI_.drag }

      dlg.add_action_callback('mark_end') do |_c, _p|
        if Rig.mark_end(Sketchup.active_model)
          refresh
          status('End position B saved. Move the camera to the START, then generate.')
        end
      end
      dlg.add_action_callback('clear_end') do |_c, _p|
        Rig.clear_end(Sketchup.active_model); refresh; status('End position cleared.')
      end
      dlg.add_action_callback('goto_end') do |_c, _p|
        UI_.goto_end; refresh; status('Camera moved to end position B.')
      end

      dlg.add_action_callback('generate') do |_c, p|
        st = Rig.state(Sketchup.active_model)
        next unless st
        mode    = p['mode'].to_s
        arc     = p['arc'].to_f
        count   = p['count'].to_i
        seconds = p['seconds'].to_f
        prefix  = p['prefix'].to_s.strip
        prefix  = 'Shot' if prefix.empty?
        if mode == 'ab' && st['end'].nil?
          status('A to B needs an end position. Use Set B first.')
          next
        end
        arc = 0.0 if mode == 'ab'
        n = Shots.generate(Sketchup.active_model, st, count, seconds, mode, prefix, arc)
        total = (n * seconds).round(1)
        status("Created #{n} scenes (#{prefix}_01 to #{prefix}_#{format('%02d', n)}), " \
               "#{total}s total. Rig hidden in all of them.")
      end

      dlg.add_action_callback('add_still') do |_c, p|
        st = Rig.state(Sketchup.active_model)
        next unless st
        name = Shots.add_single(Sketchup.active_model, st,
                                p['prefix'].to_s, p['seconds'].to_f)
        status("#{name} saved as a still. Hard cut, no fly-through.")
      end

      dlg.add_action_callback('delete_scenes') do |_c, p|
        pre = p.to_s.strip
        if pre.empty?
          status('Type a scene name prefix first.')
          next
        end
        n = Shots.delete_prefix(Sketchup.active_model, pre)
        status(n.zero? ? "No scenes start with \"#{pre}\"." : "Deleted #{n} scenes.")
      end

      dlg.add_action_callback('delete_rig') do |_c, _p|
        unless Rig.exists?(Sketchup.active_model)
          status('There is no camera in this model to delete.')
          next
        end
        UI_.overview if UI_.in_lens?
        m = Sketchup.active_model
        m.start_operation('Delete camera', true)
        Rig.erase(m)
        m.commit_operation
        m.active_view.invalidate
        refresh
        status('Camera deleted.')
      end
    end

    # ----------------------------------------------------------------

    def self.html
      <<~HTML
        <!DOCTYPE html><html><head><meta charset="utf-8">
        <style>
          /* SketchUp's own dialogs: light grey, system font, compact controls. */
          :root{--bg:#F1F1F1;--panel:#FFFFFF;--line:#CFCFCF;--ink:#262626;
                --muted:#6B6B6B;--accent:#005A9E;--accent-l:#E5F1FB;--hd:#E4E4E4}
          *{box-sizing:border-box}
          html,body{margin:0;background:var(--bg);color:var(--ink);
            font:12px/1.4 "Segoe UI",system-ui,-apple-system,sans-serif;
            overflow-x:hidden;user-select:none}
          .grp{background:var(--panel);border:1px solid var(--line);margin:6px 6px 0;border-radius:2px}
          .grp>h4{margin:0;padding:5px 8px;background:var(--hd);border-bottom:1px solid var(--line);
            font-size:11px;font-weight:600;letter-spacing:.02em}
          .grp>.body{padding:7px 8px 9px}
          label{display:block;color:var(--muted);font-size:11px;margin:6px 0 2px}
          label:first-child{margin-top:0}
          .row{display:flex;gap:6px;align-items:center}
          input[type=range]{flex:1;min-width:0;height:18px;accent-color:var(--accent)}
          input[type=number],input[type=text],select{
            border:1px solid #ABABAB;background:#fff;color:var(--ink);
            padding:2px 4px;font:12px "Segoe UI",system-ui,sans-serif;border-radius:2px}
          input[type=number]{width:62px;flex:0 0 62px;text-align:right}
          input[type=text],select{width:100%}
          button{font:12px "Segoe UI",system-ui,sans-serif;padding:4px 8px;
            background:linear-gradient(#FDFDFD,#F0F0F0);border:1px solid #ADADAD;
            border-radius:2px;color:var(--ink);cursor:pointer;margin-top:5px;width:100%}
          button:hover:not(:disabled){background:var(--accent-l);border-color:#0078D7}
          button:active:not(:disabled){background:#CCE4F7}
          button:disabled{color:#9A9A9A;background:#F5F5F5;border-color:#D0D0D0;cursor:default}
          button.go{font-weight:600}
          .two{display:flex;gap:6px}.two button{flex:1}
          .hint{color:var(--muted);font-size:10.5px;margin-top:5px;line-height:1.35}
          #pace{margin-top:5px;font-size:10.5px}
          #status{margin:7px 6px 8px;padding:5px 7px;background:#FAFAFA;
            border:1px solid var(--line);border-radius:2px;color:var(--muted);
            font-size:10.5px;min-height:28px}
          .off{opacity:.45;pointer-events:none}
        </style></head><body>

        <div class="grp"><h4>Camera</h4><div class="body">
          <select id="rigtype">
            <option value="in">Orbit around an object</option>
            <option value="out">Stand in the middle and pan</option>
          </select>
          <button class="go" onclick="sketchup.create($('rigtype').value)">Create Camera</button>
          <div class="hint" id="createHint">Select an object first. With nothing selected it uses the whole model.</div>
        </div></div>

        <div id="rigOnly">
        <div class="grp"><h4>Position</h4><div class="body">
          <label id="lAngle">Orbit angle <b id="vAngle">0</b>&deg;</label>
          <div class="row"><input type="range" id="sAngle" min="0" max="360" step="1" value="0">
            <input type="number" id="nAngle" step="1" value="0"></div>

          <label id="lElev">Elevation <b id="vElev">25</b>&deg;</label>
          <div class="row"><input type="range" id="sElev" min="-89" max="89" step="1" value="25">
            <input type="number" id="nElev" step="1" value="25"></div>

          <label id="lDist">Distance from object</label>
          <div class="row"><input type="range" id="sDist" min="1" max="20000" step="1" value="1500">
            <input type="number" id="nDist" step="1" value="1500"></div>

          <label>Tilt <b id="vTilt">0</b>&deg; &mdash; aim up or down without moving</label>
          <div class="row"><input type="range" id="sTilt" min="-70" max="70" step="1" value="0">
            <input type="number" id="nTilt" step="1" value="0"></div>

          <div id="eyehRow" style="display:none">
            <label>Camera height above centre</label>
            <div class="row"><input type="range" id="sEyeh" min="0" max="20000" step="1" value="0">
              <input type="number" id="nEyeh" step="1" value="0"></div>
          </div>

          <label id="lFov">Field of view <b id="vFov">45</b>&deg;</label>
          <div class="row"><input type="range" id="sFov" min="10" max="110" step="1" value="45">
            <input type="number" id="nFov" step="1" value="45"></div>

          <div class="two">
            <button onclick="sketchup.drag()">Drag in Model</button>
            <button onclick="sketchup.goto_end()" id="btnGoB">Go to B</button>
          </div>
        </div></div>

        <div class="grp"><h4>View</h4><div class="body">
          <div class="two">
            <button class="go" id="btnLens" onclick="sketchup.lens()">Look Through Lens</button>
            <button onclick="sketchup.overview()">Overview</button>
          </div>
          <div class="hint">In lens view the sliders update the view as you move them.</div>
        </div></div>

        <div class="grp"><h4>Shots</h4><div class="body">
          <label>Movement</label>
          <select id="mode" onchange="modeChanged()">
            <option value="orbit">Smooth orbit</option>
            <option value="match">Match cut (locked subject)</option>
            <option value="ab">A to B (fly between two positions)</option>
          </select>

          <div id="abRow" style="display:none">
            <div class="hint" id="abStatus">No end position saved.</div>
            <div class="two">
              <button onclick="sketchup.mark_end()">Set B</button>
              <button onclick="sketchup.clear_end()">Clear B</button>
            </div>
            <div class="hint">Frame the END first and save it as B, then move the
              camera to the START and generate. The turn comes from the difference
              between A and B, so arc is not used.</div>
          </div>

          <div id="arcRow">
            <label id="lArc">Arc <b id="vArc">90</b>&deg;</label>
            <div class="row"><input type="range" id="sArc" min="0" max="360" step="5" value="90">
              <input type="number" id="nArc" step="5" value="90"></div>
          </div>

          <label>Number of scenes</label>
          <div class="row"><input type="range" id="sCount" min="2" max="120" step="1" value="40">
            <input type="number" id="nCount" step="1" value="40"></div>

          <label>Seconds per scene</label>
          <div class="row"><input type="range" id="sSec" min="0.1" max="5" step="0.1" value="0.5">
            <input type="number" id="nSec" step="0.1" value="0.5"></div>

          <div id="pace"></div>

          <label>Scene name prefix</label>
          <input type="text" id="prefix" value="Shot">

          <button class="go" onclick="gen()">Generate Scenes</button>
          <button onclick="still()">Add Still Shot</button>
        </div></div>
        </div>

        <!-- Always available. Scenes outlive the camera, so deleting them must
             never depend on a camera existing. -->
        <div class="grp"><h4>Clean Up</h4><div class="body">
          <label>Delete scenes whose name starts with</label>
          <div class="row">
            <input type="text" id="delPrefix" value="Shot" style="flex:1">
            <button style="width:auto;margin-top:0;white-space:nowrap"
              onclick="sketchup.delete_scenes($('delPrefix').value)">Delete</button>
          </div>
          <button onclick="sketchup.delete_rig()">Delete Camera Object</button>
          <div class="hint">These work whether or not a camera exists.</div>
        </div></div>

        <div id="status">Select an object, then Create Camera.</div>

        <script>
          // Ctrl+scroll zooms the embedded browser and the level sticks. Block it.
          document.addEventListener('wheel', function(e){ if(e.ctrlKey) e.preventDefault(); }, {passive:false});
          document.addEventListener('keydown', function(e){
            if(e.ctrlKey && ['+','-','='].indexOf(e.key)>=0) e.preventDefault(); });

          function $(id){ return document.getElementById(id); }
          var lock=false, isOut=false, hasRig=false;
          var pairs=[['sAngle','nAngle'],['sElev','nElev'],['sDist','nDist'],['sTilt','nTilt'],
                     ['sEyeh','nEyeh'],['sFov','nFov'],['sArc','nArc'],['sCount','nCount'],['sSec','nSec']];
          var live=['sAngle','nAngle','sElev','nElev','sDist','nDist','sTilt','nTilt','sEyeh','nEyeh','sFov','nFov'];

          pairs.forEach(function(p){
            var s=$(p[0]), n=$(p[1]);
            s.addEventListener('input', function(){ n.value=s.value; tick(p[0]); });
            n.addEventListener('input', function(){ s.value=n.value; tick(p[1]); });
          });
          function tick(id){
            labels();
            if(live.indexOf(id)>=0) send(); else pace();
          }
          function labels(){
            $('vAngle').textContent=$('nAngle').value;
            $('vElev').textContent=$('nElev').value;
            $('vTilt').textContent=$('nTilt').value;
            $('vFov').textContent=$('nFov').value;
            $('vArc').textContent=$('nArc').value;
          }
          function send(){
            if(lock||!hasRig) return;
            sketchup.update({ distance:+$('nDist').value, elev:+$('nElev').value,
              angle:+$('nAngle').value, tilt:+$('nTilt').value,
              fov:+$('nFov').value, eyeh:+$('nEyeh').value });
            pace();
          }
          function pace(){
            var m=$('mode').value, arc=(m==='ab')?90:+$('nArc').value;
            var n=+$('nCount').value, sec=+$('nSec').value, fov=+$('nFov').value;
            if(!n||!sec||!fov){ $('pace').textContent=''; return; }
            var total=n*sec, dps=arc/total, px=(dps/fov)*1920/30;
            if(m==='match'){
              $('pace').textContent=total.toFixed(1)+'s total, '+n+' hard cuts of '+sec.toFixed(1)+'s';
              $('pace').style.color='#6B6B6B'; return;
            }
            var v = px<=8 ? 'smooth' : (px<=14 ? 'a little quick' : 'too fast \\u2014 add scenes or seconds');
            $('pace').textContent=total.toFixed(1)+'s total, '+dps.toFixed(1)+' deg/sec, ~'+px.toFixed(0)+' px per frame ('+v+')';
            $('pace').style.color = px<=8 ? '#1A7F37' : (px<=14 ? '#6B6B6B' : '#B33A22');
          }
          function modeChanged(){
            var m=$('mode').value;
            $('abRow').style.display = (m==='ab')?'block':'none';
            $('arcRow').style.display = (m==='ab')?'none':'block';
            pace();
          }
          function gen(){
            sketchup.generate({ mode:$('mode').value, arc:+$('nArc').value,
              count:+$('nCount').value, seconds:+$('nSec').value, prefix:$('prefix').value });
          }
          function still(){
            sketchup.add_still({ prefix:$('prefix').value, seconds:+$('nSec').value });
          }
          $('prefix').addEventListener('input', function(){ $('delPrefix').value=$('prefix').value; });
          function setStatus(t){ $('status').textContent=t; }
          function setNoRig(){
            hasRig=false; $('rigOnly').className='off';
            setStatus('Select an object, then Create Camera.');
          }
          function setState(st){
            lock=true; hasRig=true; $('rigOnly').className='';
            isOut=!!st.outward; $('rigtype').value=isOut?'out':'in';
            $('nAngle').value=$('sAngle').value=Math.round(st.angle);
            $('nElev').value =$('sElev').value =Math.round(st.elev);
            $('nDist').value =$('sDist').value =Math.round(st.distance);
            $('nTilt').value =$('sTilt').value =Math.round(st.tilt);
            $('nFov').value  =$('sFov').value  =Math.round(st.fov);
            $('nEyeh').value =$('sEyeh').value =Math.round(st.eyeh);
            $('sDist').max = Math.max(1000, Math.round(st.distance*4));
            $('sEyeh').max = Math.max(1000, Math.round(Math.abs(st.eyeh)*5+500));
            $('eyehRow').style.display = isOut?'block':'none';
            $('lAngle').innerHTML = (isOut?'Facing ':'Orbit angle ')+'<b id="vAngle">'+Math.round(st.angle)+'</b>&deg;';
            $('lElev').innerHTML  = (isOut?'Pitch ':'Elevation ')+'<b id="vElev">'+Math.round(st.elev)+'</b>&deg;'+(isOut?' \\u2014 negative looks down':'');
            $('lDist').textContent = isOut?'Preview distance \\u2014 only moves the guide box':'Distance from object';
            $('lFov').innerHTML   = 'Field of view <b id="vFov">'+Math.round(st.fov)+'</b>&deg;'+(isOut?' \\u2014 this is the zoom':'');
            $('lArc').innerHTML   = (isOut?'Pan ':'Arc ')+'<b id="vArc">'+$('nArc').value+'</b>&deg;';
            $('btnLens').textContent = st.lens ? 'Lens View Is On' : 'Look Through Lens';
            $('abStatus').textContent = st.hasEnd ? 'End position B is saved.' : 'No end position saved.';
            $('abStatus').style.color = st.hasEnd ? '#1A7F37' : '#6B6B6B';
            $('btnGoB').disabled = !st.hasEnd;
            lock=false; pace();
          }
          setNoRig(); modeChanged(); labels();
          // Ask Ruby for the current state now that the page exists.
          if (window.sketchup && sketchup.ready) { sketchup.ready(); }
        </script>
        </body></html>
      HTML
    end

  end
end
