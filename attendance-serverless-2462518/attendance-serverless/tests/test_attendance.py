import importlib.util
from pathlib import Path
import unittest
ROOT = Path(__file__).resolve().parents[1]

def load(cloud):
    spec = importlib.util.spec_from_file_location(cloud, ROOT / cloud / 'attendance.py')
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod

class AttendanceTests(unittest.TestCase):
    def test_valid(self):
        for cloud in ('aws','gcp'):
            summary = load(cloud).summarise((ROOT/'samples/valid.csv').read_bytes())
            self.assertEqual(summary['number_of_students'], 5)
            self.assertEqual(summary['average_attendance_percentage'], 79)
            self.assertEqual([x['student_id'] for x in summary['students_below_75']], ['S002','S004'])
    def test_missing_column(self):
        for cloud in ('aws','gcp'):
            mod = load(cloud)
            with self.assertRaisesRegex(mod.InvalidFile, 'classes_attended'):
                mod.summarise((ROOT/'samples/missing_column.csv').read_bytes())
    def test_non_csv(self):
        for cloud in ('aws','gcp'):
            self.assertFalse(load(cloud).is_csv('not_csv.txt'))
    def test_invalid_rows(self):
        for cloud in ('aws','gcp'):
            mod = load(cloud)
            for row in ('S1,A,0,0', 'S1,A,5,6', 'S1,A,5,x', 'S1,A,5'):
                with self.assertRaises(mod.InvalidFile):
                    mod.summarise(('student_id,name,classes_held,classes_attended\n'+row).encode())
    def test_boundary_and_names(self):
        for cloud in ('aws','gcp'):
            mod = load(cloud)
            self.assertEqual(mod.summarise(b'student_id,name,classes_held,classes_attended\nS1,A,4,3')['students_below_75'], [])
            self.assertNotEqual(mod.summary_name('valid.csv'), mod.summary_name('valid.csv'))

if __name__ == '__main__': unittest.main()
