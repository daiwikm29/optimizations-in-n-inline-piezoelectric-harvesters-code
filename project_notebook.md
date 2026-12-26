This is my projet notebook that I will use to document my journey through this project.
Although this project is started quite late, much lit reviews have been done and extensive knowledge in regard to how the physics work in terms of coding the equations and such is already done and gained through experiences with a previous project. So now I know exactly what I need to do conceptually and it simply must be done.

12-21-26 ------------------------
Decided to create this project with the goal of using waterlily to run my many optimization and physics simulation.
Setting up repo with its basic files.
Also transferred all of the waterlily files for how the packages behave and reciepts for all of the packages installed.

Trying to learn how to use julia by making a simple example of water flow rushing past a fixed circle.

Blockage test plan. I will change only the tank height (m = 64, 128, 256) and compare with Park et al. (1998) at Re = 100: St = 0.165, mean drag = 1.33. I predict that St and drag will both fall as the tank gets taller. Test A (falling toward): passes if St and drag both drop at each taller height. Test B (landing there): passes if, at m = 256, both are within 5% of the published values: St 0.157–0.173 and drag 1.26–1.40. If A passes but B fails, I will conclude that blockage is one cause of the difference but not the only one, and I will test the distance to the outlet next. I kept n = 96 and the circle at x = 32 in every run so that height is the only thing that changes. If the tank length changed too, I couldn't tell which one affected the results.

m	   Blockage	   Period	   St	      Mean drag
64	   25%	       4.45.       0.225      1.974
128	   12.5%	   5.169	   0.193	  1.572
256	   6.25%	   5.261.      0.190      1.527 

Making the tank taller lowered both St and mean drag toward the published values, so blockage is one cause of the difference. It is not the only cause, because at m = 256 both were still about 15% too high. Going from m = 128 to m = 256 lowered St by only about 2% and drag by about 3%, so a taller tank alone probably won't close the gap. The next test is moving the outlet farther from the circle. A passed and B failed

Prediction: As the outlet moves back, St and mean drag will both fall, then level off. At n = 96 the outlet is only 4 diameters behind the circle, and the simulation forces the water leaving there to a uniform speed. That disturbs the swirls while they are still forming, which changes how often they shed and the force on the circle. With more room, the outlet should matter less.

If the values stop changing but are still too high: The outlet is now far enough away, so it can't explain the difference that is left. The next suspect is the inlet. The center of the circle is at x = 32 and D = 16, so there are only 32 / 16 = 2 diameters of water in front of it. The incoming flow is held at a fixed speed too close to the circle, without enough room to slow down and spread around it, which could raise the drag. Next I would move the inlet farther away and keep the outlet distance the same.
Level off means it starts to change less than 1%

n	  First peak   10 waves later	Period	St	       Mean drag
160	  233.514	   290.822	        5.731	0.1745     1.433
288	  235.105	   293.519	        5.841	0.1712	   1.427
544	  235.222	   293.605	        5.838	0.1713	   1.425

I predict that testing the inlet will be the final factor that must be change in order for our results to match the published results. I expect drag and St to both decrease and reach within 5% of the published values.

Conclusion: Moving the circle farther from the inlet (2 to 16 diameters) lowered mean drag by 3.6%, from 1.427 to 1.375, but changed St by less than 0.2%. The effect leveled off by x = 128, since moving to x = 256 changed both values by less than 0.1%. I will use x = 128, n = 384, m = 256 from now on. With this setup, St (0.171) and drag (1.375) are 3.6% and 3.4% above Park et al. (1998), so both pass my 5% match test.

I predict that St will stay about the same and so will drag force it will just get maybe vary ever so slightly.
the change from D = 16 to 32 is small enough if Sf and mean drag cange by less than 1%.
If either value is changed by more than 1% i will run D = 64 and compare that to 32 since that owuld mean D=16 is too course.

16	0.17095	1.3752
32	0.17184	1.3638

They ended up staying relatively the same both changing within 1%

12/22/26 --------------------
Committed and pushed the repo.
Now that Waterlily does all of the physics work for us, the equations that govern everything in realtion to the phsycis to power output must be selected from song et al's paper.

Read the paper by Song et Al called Modeling, Validation, and Performance of Two Tandem
Cylinder Piezoelectric Energy Harvesters in Water Flow and selected equations that need to be included for our harvesters.

I am testing whether my new moving-body code gives the right answer when the circle stays still, with its position and velocity left at 0. I already know the answer for a still circle, so if this run doesn't match my circle example, the problem is in the new code and not the harvester, which isn't connected yet. A match would show that the new code hasn't changed the flow, but not that the motion is right, because nothing moves here.

I will use D = 16, n = 384, m = 256, the circle at (128, 128) and Re = 100, running to t = 300 and averaging from 230. The numbers to match are St = 0.171 and a mean drag of 1.375, from my earlier run with the same tank. To pass, both must be within 0.5%, which means St between 0.1701 and 0.1719 and drag between 1.368 and 1.382. I chose 0.5% because the tank, grid and Re are the same, so the answers should be almost identical, with a little room for rounding and for saving the forces more often.

If it fails, I will not connect the harvester or loosen the rule. I will check the settings, the starting position and velocity, the force's sign and scaling, and the averaging, then change one thing at a time and rerun.

I chose three equations from Song et al the two equations in equation 1 of sont et al and equation 14. In order to make them work smoothly in the project many dimensionless units were used which requires scaling on all the different types of units. 

After creating the script for the harvester many checks and tests were developed all of which isolated different parts to see if anything was failing, and all tests and checks were passed.


However some limits to make note of is that a Re of 100 may not be realistic and the flow is 2d, plus passing the energy check which is a check on the energy aspects of the equations that build a harvester, doesnt prove if everything on the outside of the harvester that wold effect those parts is right.

Now i am coupling the harvester so that it updates the water around it as well and in turn also updates the peizo element of the harvester. For this reason I have two Runs set up:

I am comparing Run A with Shiels et al. (2001) at Re = 100, as cited in Yan & Franck (2026), Appendix B, Table 4, case 4 (page 22). Their mass is 5.0 and stiffness is 8.74, with no damping. They divide by ½ρ and my code divides by ρ, so I halved both to get M = 2.5 and K = 4.37. Their amplitude is 0.57 diameters and their frequency is 0.194. I will accept a frequency within 2% (0.190 to 0.198) and an amplitude within 10% (0.513 to 0.627). The limits aren't tighter because Shiels used a different simulation method, and my frequency shifts by about 1% when the grid, step size or tank height changes. 

For energy, the difference between what the water puts in and what is used or stored must be less than 0.1% of the energy from the water. I will call the swings steady if the amplitude from t = 200 to 250 is within 1% of the amplitude from t = 250 to 300. If they aren't steady, I will run for 100 longer and start averaging 100 later. If the energy, frequency or amplitude fails, I will check my settings and code for mistakes. I will not change M or K to force a match, and I will report the result either way.

Run B uses the same circle, mass, stiffness and water as Run A, but with the piezo on. Θ = 0.511 and R = 0.70 are calculated from Song et al. (2021), Table 1 and Equations 12 and 13. I kept their coupling ratio (0.0597) and their R·Cp·ω (0.852). I can't compare my power with theirs, because by my calculation they tested at Re of about 2,300 to 4,900 and mine is 100.

I expect the circle to swing less than in Run A, because the piezo takes energy out of the motion. To pass, the amplitude must be lower than in Run A, and the energy difference must be less than 0.1% of the energy from the water. The average power must also be within 2% of the hand formula P = (Θ·ω·A)²·R / (2·(1 + (ω·R·Cp)²)), where A is my amplitude and ω = 2π × my frequency.

I will call the swings steady if the amplitude from t = 200 to 250 is within 1% of the amplitude from t = 250 to 300. If they aren't, I will run for 100 longer and start averaging 100 later. If another check fails, I will look for mistakes in my settings and code. I will not change Θ or R to get a better answer, and I will report the result either way.       

Results of Run A:
Check	    result	    Target	Difference	Limit	Verdict
Frequency	0.1938	    0.194	−0.1%	    2%	    Pass
Amplitude	0.534	    0.57	−6.4%	    10%	    Pass
Energy diff	5.0e-8	    0	    7.0e-6% 	0.1%	Pass

With the piezo off, the circle swung 0.534 diameters at a frequency of 0.1938. The frequency is within 0.1% of Shiels et al. (2001), as cited in Yan & Franck (2026), and the amplitude is 6.4% lower. Both are inside my limits, and the energy balanced to far better than 0.1%. The amplitude gap is still unexplained

Results of Run B:
Check	    result	Compared	  Diff	 Limit	Verdict
Amp	        0.494	Run A: 0.534  7.5%   lower	Pass
Avg power	0.01910	Hand: 0.01918 −0.4%	  2%	Pass
Energy diff	−2.9e-5	0	          0.0006% 0.1%	Pass

With the piezo on, the circle swung 0.494 diameters at a frequency of 0.1942, and the average power was about 0.019 (dimensionless). The swing was 7.5% smaller than in Run A, as expected, because the piezo takes energy out of the motion. The power was within 0.4% of the hand formula, and the energy balanced to within 0.001%. About 90% of the energy from the water went to the resistor, and the rest was still stored at the end. This is a simulation at Re = 100 using ratios calculated from Song et al. (2021), so it is not a prediction of their measured power.

I will run Run B again with half the step size. If the average power changes by less than 2%, my normal step size is small enough.

I repeated Run B with half the step size. The average power changed from 0.0191 to 0.0192, a change of 0.7%, which is inside my 2% limit. The amplitude and frequency also changed by less than 1%, and the energy difference got about 5 times smaller. My normal step size is small enough, so I will use it for the next runs. I report the Run B power as about 0.019 (dimensionless).

12/23/26------------

Today I plan to start creating row.jl which will take in a list or an array of values that are the gaps between harvesters so for N amount of gaps passed in there are N+1 harvesters that must be simulated. And then the function will go through the process of calculating the total and final power output. 
Some things to Calrify before I begind is that a Gap is measured center to center, the take will habe to grow to the necsaary size to hold each run, However only the length of the take shall change.
As of t_end being 300, and whether or not that is enough we will track the change in the energy output and then when all harvesters have started reaching a steady energy output then we will recognize it as being long enough.
A run is steady when, for every harvester, the average power in its last 4 windows of 5 swings stays within 2%. I start checking at 100 + 2 × the row length and stop at 600. Runs that reach 600 without settling are saved as "not steady".
The smallest gap is going to be 2, previously it was 1 but after a concern brought up buy claude I realized it could still fail as a minimum so i raised it to two.

Now I am going to rest this function by only plugging in one harvester and seeing what happens and how it matches up to running one harvester on its own.
For reference Windows start when the circle passes the middle going up. Final power is averaged over the last 100 time units. runing row should be wihtin 1% of Run B and energy must be within 0.1% of the run where average power givin over the last 100 time units.

To check that my code handles gaps correctly, I copied a published case with two circles 5 diameters apart on separate springs at Re = 100 (Sharma and Bhardwaj 2023, Case 1). I predicted that my swing sizes would be within 10% of the paper's and my frequencies within 5%. I also predicted that the front circle would swing more in Test A and the back circle would swing more in Test B.

In Test A, the front circle swung 0.508 diameters and the paper's swung 0.57, so mine was 10.9% low and failed my limit. The back circle swung 0.416 and the paper's swung 0.38, so mine was 9.4% high and passed. The front circle did swing more, as predicted, and both had settled by t = 1200.  I read the paper's amplitudes off a graph, so they could be off by about 0.02. Because Test A's front circle missed the limit, I did not count the gap check as passed.

I think my tank was too short. It was 16 diameters tall and the paper's was 30, so the water may have been squeezed and sped up as it passed the circles. To test this, I am repeating the runs with a tank 32 diameters tall and changing nothing else. I already expect Test A's front circle to improve. I predict that Test B will also move closer to the paper. I am keeping the same limits of 10% and 5%. If the results still miss, tank height is not the whole problem, and I will test the grid next.

12/24/26
Today I wanted to starting getting into the process of getting the optimization algorithms, and sweep scripts ready so that after today hopefully i can run my vast amount of runs. But before I continue wanted to document my synthesis of rules and regulations of sorts for our runs.

RULES FOR FINDING AND COMPARING THE BEST LAYOUTS
1. SETUP
Main results use U* = 4.752, chosen after seeing the speed scan.
Every gap is 1.5D to 12D, center to center, for every number of harvesters.
The smallest gap is 1.5D, not 2D, because earlier studies found their best
spacings below 2D (Shan 1.7D, Cheng 1.3D to 1.5D).
Run 2 to 5 harvesters first. Do 6 to 8 only if there is time.

2. EVEN AND IRREGULAR
Even: all gaps are equal. Irregular: the gaps are not all equal.
2 harvesters have one gap, so they are always even. Comparing starts at 3.

3. WINNING
Score: total average power of the whole row.
To win, a layout must be ahead by more than the error size on the normal setup AND still be higher in both rechecks. Otherwise it is a tie.
If a recheck is unsteady, there is no verdict.

4. RECHECKS
Two separate runs for each layout: the finer grid, and the 32D tank.
Always recheck the best irregular, the best even, and the even layout with
the same total length as the best irregular.
Add the highest others within the error size, up to 5 in total.
List any that didn't fit.

5. ERROR SIZE
For each test layout, add the sizes of the changes in total power from the half step, the finer grid and the 32D tank. Divide by the best layout's
normal total.
Use three different steady 3-harvester layouts: the best one, one with a
1.5D gap, and a long one (gaps near 12D). The largest answer is the error size.
For every other n, do the same sum on its best layout. If it is bigger, use
it for that n and redo the comparison. Never use a smaller one.

6. UNSTEADY RUNS
Unsteady and failed runs are never ranked.
Cutoff = best steady total in that comparison x (1 - error size).
A layout "might win" if its highest recent window reaches the cutoff.
For each n, if 10 or fewer are unsteady, rerun them all to t = 1200.
If more, rerun those that might be best overall, might be the best even, are
the same-length even layout, or still had rising power.
If one is still unsteady and might win, name it and give no verdict for that
comparison. Otherwise leave it out and list it.

7. LIMITS
A best layout with a gap at 12D is at the edge, not a proven best. Extend
that search to 16D if there is time. If not, say so.
For 4 or more harvesters, say "best found", because not every layout was run.

8. STILL UNDECIDED
What counts as "still had rising power".
The exact size of the finer grid.

ORDER: error size, then reruns, then rechecks, then verdicts.
All runs are planned to stop by Dec 28 at noon.

## My predictions (Dec 24, 2026)
Written before the runs past 8D, the runs with 4 or more harvesters, and the
rechecks. I had already seen the runs for 2 and 3 harvesters up to 8D.

**1. What happens to total power when the gaps go past 8D?**
I predict it will keep increasing, but it might not beat the layouts where the
harvesters are close together. From pictures and simulations of the vortices
coming off a harvester, the strongest forces seem to be right around it, and
they get weaker farther downstream. So I think power will be highest at close
gaps, drop at moderate gaps (about 4D to 8D), then rise again at large gaps
as each harvester gets closer to working independently.

**2. For each number of harvesters, will even or uneven gaps win?**
I think uneven gaps will win, because each harvester has a different amount of
vortices and water pushing on it.

**3. Will the best pattern stay the same as the row grows?**
I think a similar pattern will show up, but not with exactly the same numbers.
By "similar" I mean maybe the gaps follow some curve with the same shape but based on the number harvesters the cruve might be in a different case, this is easy to test for regular spacings because we can simply plot a graph with the number of harvesters being the horizontal axis and the vertical axis being the optimal spacing and see if it follows a trend.

**4. Which position in the row will make the most power?**
I think the last one will, because it has the forces from all the previous
harvesters hitting it.

**5. Which will change the results most: time step, grid or tank?**
I think the grid will, because it determines the accuracy the most.

12/25/26 Merry Chrismtas

I am aiming to merge the compute of both my Mac and my Windows PC to achieve higher compute. I have tested run sweep on the windows PC and they must both be in 0.1% aggrement in order to continue.
