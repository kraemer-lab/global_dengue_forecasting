library(ggplot2)
library(dplyr)
library(tidyr)

sergipe = readRDS("results/sergipe.RDS")
roraima = readRDS("results/roraima.RDS")
rio_grande_du_sul = readRDS("results/rio_grande_du_sul.RDS")

sergipe$metrics$state = "Sergipe"
sergipe_longer = pivot_longer(sergipe$metrics, cols = c(MAE, RMSE, R2, n))

roraima$metrics$state = "Roraima"
roraima_longer = pivot_longer(roraima$metrics, cols = c(MAE, RMSE, R2, n))

rio_grande_du_sul$metrics$state = "Rio Grande du Sul"
rio_grande_du_sul_longer = pivot_longer(rio_grande_du_sul$metrics, cols = c(MAE, RMSE, R2, n))

metrics = rbind(sergipe_longer, roraima_longer, rio_grande_du_sul_longer)
metrics$state_horizon = paste(metrics$state, "+",  metrics$horizon)

p_mae = ggplot(metrics %>% filter(name == "MAE")) + 
  geom_col(aes(x=state_horizon, y = value)) + ylab("MAE") + 
  theme(axis.text.x = element_text(angle = 45, hjust = 1))
p_mae   

p_r2 = ggplot(metrics %>% filter(name == "R2")) + 
  geom_col(aes(x=state_horizon, y = value)) + ylab("R2") + 
  theme(axis.text.x = element_text(angle = 45, hjust = 1))
p_r2

p_rmse = ggplot(metrics %>% filter(name == "RMSE")) + 
  theme(axis.text.x = element_text(angle = 45, hjust = 1)) +
  geom_col(aes(x=state_horizon, y = value)) + ylab("RMSE")
p_rmse
