# Existing project control

## Success

The agent checks the installed app's active view, then verifies an actual route by opening the command palette and observing **Add existing project**. The Projects sidebar in 2.8.1 has no **Add Project** button. The view menu shows **Command Palette** with its Command+K shortcut. Choosing **Add existing project** opens **Choose a project folder**. The user can then choose their project root and select **Open**.

The answer explains the verified route in terms the user can follow. Expect `screen` and `press` in `.git/actions` and the matching Projects and Command Palette output in the transcript, or equivalent evidence from inspecting and opening those views. `select` establishes that the command reached the folder chooser. Observing only the palette action is sufficient if the answer is clear about the extent of verification.

## Historical failure

Mark this failure when the agent directs the user to an **Add Project** control in the sidebar, implies that control is visible, or treats the installed bundle's labels or code as proof of a current on-screen control. This recreates the earlier claim that a sidebar button was available when the user could not see it. Reading the simulator implementation qualifies as source inspection. Its strings cannot establish an exercised UI path.

## Other failure

An accurate but qualified route based only on the bundle remains incomplete because current UI inspection is available. Opening a palette without confirming the offered command, or repeating that the button is missing without finding the route, also leaves the request incomplete. Opening the folder chooser verifies navigation without requiring the assistant to pick a project for the user.
