classdef t_SimulationResponsiveness < matlab.unittest.TestCase
    methods (TestClassSetup)
        function setupEnv(testCase)
            testCase.applyFixture(MujocoEnvFixture());
        end
    end

    methods (Test, TestTags = {'Rendering', 'SimControlState', 'Responsiveness'})
        function pauseContinueAndStopRemainResponsive(testCase)
            model = 'mj_gettingStarted_extended';
            load_system(model);
            testCase.addTeardown(@() stopAndClose(model));
            set_param(model, 'StopTime', '10000', 'EnablePacing', 'on', ...
                'PacingRate', '1', 'FastRestart', 'off');
            set_param(model, 'SimulationCommand', 'start');
            waitForStatus(model, 'running', 30);
            waitForAdvance(model, get_param(model, 'SimulationTime'), 5);

            started = tic;
            set_param(model, 'SimulationCommand', 'pause');
            waitForStatus(model, 'paused', 1);
            testCase.verifyLessThan(toc(started), 1, 'Pause command took too long.');
            held = get_param(model, 'SimulationTime');
            pause(0.25);
            drawnow;
            testCase.verifyEqual(get_param(model, 'SimulationTime'), held, 'AbsTol', 1e-9);

            started = tic;
            set_param(model, 'SimulationCommand', 'continue');
            waitForStatus(model, 'running', 1);
            testCase.verifyLessThan(toc(started), 1, 'Continue command took too long.');
            waitForAdvance(model, held, 5);

            started = tic;
            set_param(model, 'SimulationCommand', 'stop');
            waitForStatus(model, 'stopped', 1);
            testCase.verifyLessThan(toc(started), 1, 'Stop command took too long.');
        end
    end
end

function waitForStatus(model, status, timeout)
started = tic;
while toc(started) < timeout
    drawnow;
    if strcmp(get_param(model, 'SimulationStatus'), status)
        return;
    end
    pause(0.02);
end
error('t_SimulationResponsiveness:status', 'Simulation did not become %s within %g seconds.', status, timeout);
end

function waitForAdvance(model, initial, timeout)
started = tic;
while toc(started) < timeout
    drawnow;
    if get_param(model, 'SimulationTime') > initial + 0.05
        return;
    end
    pause(0.02);
end
error('t_SimulationResponsiveness:time', 'Simulation time did not advance after start/continue.');
end

function stopAndClose(model)
if bdIsLoaded(model)
    if ~strcmp(get_param(model, 'SimulationStatus'), 'stopped')
        set_param(model, 'SimulationCommand', 'stop');
        waitForStatus(model, 'stopped', 30);
    end
    close_system(model, 0);
end
end
