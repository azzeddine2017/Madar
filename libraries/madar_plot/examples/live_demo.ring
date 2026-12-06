load "madar_plot.ring"

plt_figure(800, 450, "MadarPlot Live Server Demo")
plt_plot([1, 2, 3, 4, 5], [10, 25, 18, 40, 35], [:label = "Live Curve", :color = "#10b981"])
plt_title("Live HTTPLib Preview")
plt_serve(8095)
