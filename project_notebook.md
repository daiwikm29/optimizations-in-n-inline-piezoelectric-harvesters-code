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