require 'sketchup.rb'

module NexusCameraShots
  VERSION = '3.2.0'.freeze
  DIR = File.dirname(__FILE__)
end

require File.join(NexusCameraShots::DIR, 'rig.rb')
require File.join(NexusCameraShots::DIR, 'shots.rb')
require File.join(NexusCameraShots::DIR, 'drag_tool.rb')
require File.join(NexusCameraShots::DIR, 'ui.rb')
require File.join(NexusCameraShots::DIR, 'panel.rb')

module NexusCameraShots
  unless file_loaded?(__FILE__)

    # One click opens the panel; everything else lives inside it.
    menu = UI.menu('Camera')
    menu.add_separator
    menu.add_item('Nexus Camera') { Panel.show }
    menu.add_item('About Nexus Camera') { UI_.about }

    tb  = UI::Toolbar.new('Nexus Camera')
    cmd = UI::Command.new('Nexus Camera') { Panel.show }
    cmd.tooltip = 'Nexus Camera'
    cmd.status_bar_text = 'Open the Nexus Camera panel'
    cmd.set_validation_proc { Panel.visible? ? MF_CHECKED : MF_UNCHECKED }
    tb.add_item(cmd)
    tb.restore

    file_loaded(__FILE__)
  end
end
