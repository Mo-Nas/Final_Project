#ifndef LCD_INTERFACE_H
#define LCD_INTERFACE_H

void lcd_command(unsigned char cmnd);
void lcd_init(void);
void lcd_data(unsigned char data);
void lcd_print(char *str);

#endif // LCD_INTERFACE_H
